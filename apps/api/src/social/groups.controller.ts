import {
  BadRequestException,
  Body,
  ConflictException,
  Controller,
  ForbiddenException,
  Get,
  Param,
  Post,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { Actor, AuthGuard } from '../auth/auth.guard';
import { FeatureFlagsService } from '../feature-flags/feature-flags.service';
import { assertAllowed, one, parse, short, userKey, type Sql } from '../common';
import { EventsService } from './events.service';
import { membership, requireManager } from './chat-policy';

import { firstOption, requireOption } from './decoration-catalog';
const avatar = short(120);
const access = z.enum(['open', 'approval', 'invite']);
const options = z
  .object({
    title: short(40),
    avatar,
    description: z.string().trim().max(250),
    access,
    announcement: z.string().trim().max(1000),
    welcome: z.string().trim().max(250),
    silenced: z.boolean(),
  })
  .partial()
  .strict();

@Controller()
@UseGuards(AuthGuard)
export class GroupsController {
  constructor(
    private readonly db: DatabaseService,
    private readonly flags: FeatureFlagsService,
    private readonly events: EventsService,
  ) {}

  @Post('groups')
  async create(@Actor() id: string, @Body() raw: unknown) {
    const b = parse(
      z.object({
        kind: z.literal('group').optional(),
        title: short(40),
        members: z.array(userKey).max(100).default([]),
        avatar: avatar.optional(),
        access: access.default('approval'),
        description: z.string().trim().max(250).default(''),
      }),
      raw,
    );
    this.flags.require('social.groups.create', id);
    const members = Array.from(new Set(b.members)).filter((p) => p !== id);
    if (members.length) this.flags.require('social.groups.invite', id);
    const group = await this.db.transaction(async (tx) => {
      const image = b.avatar ?? (await firstOption(tx, 'cover'));
      const picture = await tx.query(
        "select 1 from content_items where kind in ('face','cover') and code=$1 and status='published'",
        [image],
      );
      if (!picture.rowCount)
        throw new BadRequestException('群头像已下架，请重新选择');
      const valid = await tx.query<{ peer: string }>(
        `select peer from connections where owner=$1 and peer=any($2) and friend and not blocked(owner,peer)`,
        [id, members],
      );
      if (valid.rows.length !== members.length)
        throw new ForbiddenException('只能邀请当前好友');
      for (const peer of members)
        this.flags.require('social.groups.join', peer);
      const result = await one<{ id: string; number: string }>(
        tx,
        `insert into threads(kind,title,avatar,description,access) values($1,$2,$3,$4,$5) returning id,number::text`,
        ['group', b.title, image, b.description, b.access],
      );
      await tx.query(
        "insert into participants(chat,member,role) values($1,$2,'owner')",
        [result.id, id],
      );
      await tx.query(
        'insert into participants(chat,member) select $1,unnest($2::text[])',
        [result.id, members],
      );
      await this.system(tx, result.id, id, '创建了群聊');
      return result;
    });
    this.events.send(members);
    return group;
  }

  private async system(tx: Sql, chat: string, id: string, action: string) {
    await tx.query(
      `insert into messages(chat,sender,kind,body) select $1,$2,'system',display_name||$3 from users where id=$2`,
      [chat, id, action],
    );
  }

  private async add(tx: Sql, chat: string, id: string, welcome: string) {
    this.flags.require('social.groups.join', id);
    const count = await one<{ n: number }>(
      tx,
      'select count(*)::int as n from participants where chat=$1',
      [chat],
    );
    if (count.n >= 500) throw new BadRequestException('已达到人数上限');
    await tx.query(
      `insert into participants(chat,member,seen) select $1,$2,coalesce(max(seq),0) from messages where chat=$1
 on conflict do nothing`,
      [chat, id],
    );
    await this.system(
      tx,
      chat,
      id,
      ' 加入了群聊' + (welcome ? '。' + welcome : ''),
    );
  }

  @Get('groups/:chat')
  async details(@Actor() id: string, @Param('chat') chat: string) {
    const member = await membership(this.db, id, chat);
    const result = await this.db.query(
      `select person($1,u) as person,p.member as id,p.role,p.nickname,p.silenced,p.joined_at as time
 from participants p join users u on u.id=p.member where p.chat=$2
 order by case p.role when 'owner' then 0 when 'admin' then 1 else 2 end,p.joined_at,u.display_name limit 500`,
      [id, chat],
    );
    return { ...member, members: result.rows };
  }

  @Post('groups/:chat/settings')
  async update(
    @Actor() id: string,
    @Param('chat') chat: string,
    @Body() raw: unknown,
  ) {
    const b = parse(options, raw);
    await this.db.transaction(async (tx) => {
      const m = await membership(tx, id, chat, true);
      requireManager(m);
      if (b.avatar) await requireOption(tx, 'cover', b.avatar);
      await tx.query(
        `update threads set title=coalesce($2,title),avatar=coalesce($3,avatar),description=coalesce($4,description),
 announcement=coalesce($5,announcement),welcome=coalesce($6,welcome),access=coalesce($7,access),silenced=coalesce($8,silenced)
 where id=$1`,
        [
          chat,
          b.title,
          b.avatar,
          b.description,
          b.announcement,
          b.welcome,
          b.access,
          b.silenced,
        ],
      );
      if (b.announcement && b.announcement !== m.announcement)
        await tx.query(
          `insert into messages(chat,sender,body,extra) values($1,$2,$3,'{"mentions":["all"]}')`,
          [chat, id, '[群公告] ' + b.announcement],
        );
    });
    await this.events.chat(chat);
    return { ok: true };
  }

  @Post('groups/:chat/join')
  async join(
    @Actor() id: string,
    @Param('chat') chat: string,
    @Body() raw: unknown,
  ) {
    this.flags.require('social.groups.join', id);
    const b = parse(
      z.object({ note: z.string().trim().max(100).default('') }),
      raw,
    );
    const joined = await this.db.transaction(async (tx) => {
      const t = await one<{ kind: string; access: string; welcome: string }>(
        tx,
        `select kind,access,welcome from threads where id=$1 and kind='group' and closed_at is null for update`,
        [chat],
      );
      const existing = await tx.query(
        'select 1 from participants where chat=$1 and member=$2',
        [chat, id],
      );
      if (existing.rowCount) return true;
      const allowed = await tx.query(
        "select 1 from participants where chat=$1 and role='owner' and not blocked(member,$2)",
        [chat, id],
      );
      if (!allowed.rowCount || t.access === 'invite')
        throw new ForbiddenException('需要邀请才能加入');
      if (t.access === 'approval') {
        const r = await tx.query(
          'insert into group_requests(chat,applicant,note) values($1,$2,$3) on conflict do nothing',
          [chat, id, b.note],
        );
        if (!r.rowCount)
          throw new ConflictException('已有申请，请到群通知中查看');
        return false;
      }
      await this.add(tx, chat, id, t.welcome);
      await tx.query(
        "update group_requests set state='accepted' where chat=$1 and applicant=$2 and state='pending'",
        [chat, id],
      );
      return true;
    });
    await this.events.chat(chat);
    return { joined };
  }

  @Post('groups/:chat/invite')
  async invite(
    @Actor() id: string,
    @Param('chat') chat: string,
    @Body() raw: unknown,
  ) {
    this.flags.require('social.groups.invite', id);
    const members = [
      ...new Set(
        parse(z.object({ members: z.array(userKey).min(1).max(100) }), raw)
          .members,
      ),
    ];
    await this.db.transaction(async (tx) => {
      const t = await membership(tx, id, chat, true);
      if (t.kind !== 'group' || (t.access === 'invite' && t.role === 'member'))
        throw new ForbiddenException('需要管理员邀请');
      for (const peer of members) {
        await assertAllowed(tx, id, peer);
        const inserted = await tx.query(
          `insert into group_requests(chat,applicant,inviter)
 select $1,$2,$3 where exists(select 1 from connections c where owner=$3 and c.peer=$2 and c.friend)
 and not exists(select 1 from participants p where p.member=$2 and p.chat=$1) on conflict do nothing`,
          [chat, peer, id],
        );
        if (!inserted.rowCount)
          throw new ConflictException('有人已在群内、已被邀请或不是好友');
      }
    });
    this.events.send(members);
    return { ok: true };
  }

  @Post('group-requests/:request')
  async decide(
    @Actor() id: string,
    @Param('request') request: string,
    @Body() raw: unknown,
  ) {
    const { accept } = parse(z.object({ accept: z.boolean() }), raw);
    const r = await this.db.transaction(async (tx) => {
      const req = await one<{
        chat: string;
        inviter: string | null;
        applicant: string;
      }>(
        tx,
        "select chat,applicant,inviter from group_requests where id=$1 and state='pending'",
        [request],
        '申请已处理',
      );
      const group = await one<{ welcome: string; kind: string }>(
        tx,
        'select welcome,kind from threads where id=$1 and closed_at is null for update',
        [req.chat],
      );
      if (req.inviter) {
        if (req.applicant !== id)
          throw new ForbiddenException('仅被邀请人可以处理');
        if (accept) {
          await assertAllowed(tx, id, req.inviter);
          await membership(tx, req.inviter, req.chat);
        }
      } else requireManager(await membership(tx, id, req.chat));
      await one(
        tx,
        "update group_requests set state=$2 where id=$1 and state='pending' returning id",
        [request, accept ? 'accepted' : 'rejected'],
        '申请已处理',
      );
      if (accept) {
        await this.add(tx, req.chat, req.applicant, group.welcome);
      }
      return req;
    });
    this.events.send([r.applicant, ...(r.inviter ? [r.inviter] : [])]);
    await this.events.chat(r.chat);
    return { ok: true };
  }

  @Post('groups/:chat/member')
  async modify(
    @Actor() id: string,
    @Param('chat') chat: string,
    @Body() raw: unknown,
  ) {
    const b = parse(
      z.object({
        peer: userKey,
        action: z.enum([
          'mute',
          'unmute',
          'admin',
          'member',
          'transfer',
          'remove',
          'leave',
          'close',
        ]),
      }),
      raw,
    );
    await this.db.transaction(async (tx) => {
      const m = await membership(tx, id, chat, true);
      if (m.kind !== 'group') throw new ForbiddenException('仅群组可用');
      const other = await membership(tx, b.peer, chat);
      if (b.action === 'close') {
        requireManager(m, true);
        await tx.query('update threads set closed_at=now() where id=$1', [
          chat,
        ]);
      } else if (b.action === 'leave') {
        if (b.peer !== id || m.role === 'owner')
          throw new BadRequestException('群主需先转让群或解散群');
        await tx.query('delete from participants where chat=$1 and member=$2', [
          chat,
          id,
        ]);
        await this.system(tx, chat, id, ' 退出了群聊');
      } else {
        requireManager(m, ['admin', 'member', 'transfer'].includes(b.action));
        if (
          id === b.peer ||
          other.role === 'owner' ||
          (m.role === 'admin' && other.role === 'admin')
        )
          throw new ForbiddenException('无法对该成员进行此操作');
        switch (b.action) {
          case 'remove':
            await tx.query(
              'delete from participants where chat=$1 and member=$2',
              [chat, b.peer],
            );
            await this.system(tx, chat, b.peer, ' 离开了群聊');
            break;
          case 'mute':
          case 'unmute':
            await tx.query(
              'update participants set silenced=$3 where chat=$1 and member=$2',
              [chat, b.peer, b.action === 'mute'],
            );
            break;
          case 'admin':
          case 'member':
            await tx.query(
              'update participants set role=$3 where chat=$1 and member=$2',
              [chat, b.peer, b.action],
            );
            break;
          case 'transfer':
            await tx.query(
              "update participants set role=case when member=$2 then 'owner' else 'member' end,silenced=false where chat=$1 and member in ($2,$3)",
              [chat, b.peer, id],
            );
            break;
        }
      }
      if (['remove', 'leave'].includes(b.action)) {
        await tx.query(
          "update group_requests set state='cancelled' where chat=$1 and inviter=$2 and state='pending'",
          [chat, b.peer],
        );
        await tx.query(
          "update call_members set state='left' where member=$2 and call in (select id from calls where chat=$1 and ended_at is null)",
          [chat, b.peer],
        );
      }
    });
    this.events.send([id, b.peer]);
    await this.events.chat(chat);
    return { ok: true };
  }
}
