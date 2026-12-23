import {
  Body,
  Controller,
  Get,
  Param,
  Post,
  Query,
  Req,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import {
  DatabaseService,
  sandbox,
  pointsEnabled,
} from '../database/database.service';
import { Actor, AuthGuard, type SessionRequest } from '../auth/auth.guard';
import { FeatureFlagsService } from '../feature-flags/feature-flags.service';
import { one, parse, short } from '../common';
import { threadsSql, callSql, storiesSql } from './queries';

@Controller()
@UseGuards(AuthGuard)
export class SocialController {
  constructor(
    private readonly db: DatabaseService,
    private readonly flags: FeatureFlagsService,
  ) {}

  @Get('sync')
  async sync(@Req() req: SessionRequest) {
    const id = req.user.id;
    const sql = async (q: string) => (await this.db.query(q, [id])).rows;
    await this.db.query(
      `with used as (update sessions set last_used=now() where token=$2)
 update users set last_seen=now() where id=$1 and (last_seen is null or last_seen<now()-interval '12 seconds')`,
      [id, req.token],
    );
    const [
      me,
      users,
      officialAccounts,
      labels,
      requests,
      groups,
      conversations,
      events,
      calls,
      wallet,
      stories,
      content,
    ] = await Promise.all([
      one<{ profile: Record<string, unknown> }>(
        this.db,
        `select person($1,u)||jsonb_build_object('settings',settings,'email',email,'demo',password_hash is null,
 'followers',(select count(*) from connections where peer=u.id and following and not blocked(owner,peer))) as profile from users u where id=$1`,
        [id],
      ),
      sql(`select person($1,u) as profile from users u where id<>$1 and suspended_at is null and not u.official and (
 exists(select 1 from connections c where (c.owner=$1 and c.peer=u.id and (c.friend or c.following or c.blocked)) or
 (c.peer=$1 and c.owner=u.id and c.following and not blocked(c.peer,c.owner)))
 or exists(select 1 from participants a join participants b using(chat) join threads t on t.id=a.chat where a.member=$1 and b.member=u.id and t.kind='direct')
 ) order by exists(select 1 from connections friend where friend.owner=$1 and friend.peer=u.id and friend.friend) desc,
          display_name limit 2000`),
      sql(`select person($1,u) as profile from users u where u.official and suspended_at is null
           order by display_name limit 100`),
      sql('select label from contact_labels where owner=$1 order by position'),
      sql(`select i.id,i.state,i.sender,i.recipient,i.note,i.created_at as time,person($1,u) as person
 from invitations i join users u on u.id=case when i.sender=$1 then i.recipient else i.sender end
 where $1 in(i.sender,i.recipient) and not blocked(i.sender,i.recipient)
 order by (i.state='pending') desc,i.created_at desc limit 100`),
      sql(`select g.id,g.chat,t.title,t.avatar,g.applicant,g.inviter,g.note,g.state,g.created_at as time,person($1,u) as person,
 case when g.inviter is not null then g.applicant=$1 else coalesce(p.role in ('owner','admin'),false) end as actionable
 from group_requests g join threads t on t.id=g.chat join users u on u.id=coalesce(g.inviter,g.applicant)
 left join participants p on p.chat=g.chat and p.member=$1
 where t.closed_at is null and (g.applicant=$1 or g.inviter=$1 or (g.inviter is null and p.role in ('owner','admin')))
 order by (g.state='pending') desc,g.created_at desc limit 100`),
      sql(threadsSql),
      sql(`select e.id,e.kind,e.target,e.body,e.seen,e.created_at as time,person($1,u) as person from events e
 join users u on u.id=e.actor where e.recipient=$1 and not blocked(e.recipient,e.actor) order by e.created_at desc limit 100`),
      sql(callSql),
      sql('select coins from wallets where user_id=$1'),
      this.flags.evaluate('social.stories.view', id).enabled
        ? sql(storiesSql)
        : [],
      this.db.query<{ revision: string }>(
        'select revision from content_revision',
      ),
    ]);
    return {
      contentRevision: content.rows[0].revision,
      me: me.profile,
      users: users.map((r: { profile: unknown }) => r.profile),
      officialAccounts: officialAccounts.map(
        (r: { profile: unknown }) => r.profile,
      ),
      labels,
      requests,
      groupRequests: groups,
      conversations,
      events,
      calls,
      pointsEnabled,
      wallet: pointsEnabled ? wallet[0] : undefined,
      stories,
      flags: Object.fromEntries(
        this.flags.evaluateForUser(id).flags.map((f) => [f.key, f.enabled]),
      ),
      sandbox,
      serverTime: new Date().toISOString(),
    };
  }

  @Get('users/search')
  async search(
    @Actor() id: string,
    @Query('q') raw = '',
    @Query('kind') kind = 'all',
  ) {
    this.flags.require('social.search', id);
    const q = raw.trim().slice(0, 100);
    const query = '%' + q.replace(/[\\%_]/g, '\\$&') + '%';
    const users = await this.db.query<{ value: unknown }>(
      `select person($1,u) as value from users u where u.id<>$1
 and not blocked($1,u.id) and u.suspended_at is null and (u.number::text=$3 or u.id=$3 or (
 coalesce(u.settings->>'searchable','true')='true' and u.display_name ilike $2))
 order by (u.number::text=$3) desc,u.display_name limit 40`,
      [id, query, q],
    );
    const groups = await this.db.query(
      `select t.id,t.kind,t.title,t.avatar as "avatarAsset",t.description,t.number::text,t.access,
 (select count(*)::int from participants where chat=t.id) as count,exists(select 1 from participants where member=$1 and chat=t.id) as joined
 from threads t where t.kind='group' and t.closed_at is null and t.access<>'invite'
 and (title ilike $2 or number::text=$3 or t.id=$3) order by t.created_at desc limit 40`,
      [id, query, q],
    );
    return {
      data: users.rows.map((r) => r.value),
      groups: groups.rows.filter(
        (g: { kind: string }) => kind === 'all' || g.kind === kind,
      ),
    };
  }

  @Get('users/:peer')
  async user(@Actor() id: string, @Param('peer') peer: string) {
    return one(
      this.db,
      `select person($1,u) as person,exists(select 1 from connections where owner=u.id and peer=$1 and following) as follower
 from users u where id=$2 and suspended_at is null and not exists(select 1 from connections where owner=$2 and peer=$1 and blocked)`,
      [id, peer],
      '用户不存在或无法访问',
    );
  }

  @Post('events/read')
  async read(@Actor() id: string) {
    await this.db.query(
      'update events set seen=true where recipient=$1 and not seen',
      [id],
    );
    return { ok: true };
  }

  @Post('reports')
  async report(@Actor() id: string, @Body() raw: unknown) {
    const b = parse(
      z.object({
        kind: z.enum([
          'user',
          'message',
          'post',
          'story',
          'group',
          'feedback',
          'account',
        ]),
        target: short(200),
        body: short(500),
      }),
      raw,
    );
    return one(
      this.db,
      'insert into reports(author,kind,target,body) values($1,$2,$3,$4) returning id',
      [id, b.kind, b.target, b.body],
    );
  }
}
