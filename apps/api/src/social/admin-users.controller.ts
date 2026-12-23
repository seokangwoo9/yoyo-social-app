import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Param,
  Post,
  Query,
  Req,
  UseGuards,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { one, parse, short, userKey } from '../common';
import { DatabaseService } from '../database/database.service';
import {
  DevAdminGuard,
  type AdminRequest,
} from '../feature-flags/dev-admin.guard';
import { FeatureFlagsService } from '../feature-flags/feature-flags.service';
import { EventsService } from './events.service';
import { AccountLevelService } from '../account-level/account-level.service';

type UserRow = {
  id: string;
  name: string;
  number: string;
  level: number;
  avatar: string | null;
  coins: number | null;
  xp: number;
};
const profile = `u.id,u.display_name as name,u.number::text,u.account_level as level,u.bio,
 u.account_xp::int as xp,
 u.created_at as "createdAt",u.last_seen as "lastSeen",u.suspended_at is not null as suspended,
 u.password_hash is null as demo,
 (select asset from content_items where kind='face' and code=u.avatar_asset limit 1) as avatar,
 case when $2::boolean then coalesce(w.coins,0) end as coins`;
const fromUsers =
  ' from users u left join wallets w on w.user_id=u.id where not u.official ';
@Controller('admin/users')
@UseGuards(DevAdminGuard)
export class AdminUsersController {
  constructor(
    private readonly db: DatabaseService,
    private readonly flags: FeatureFlagsService,
    private readonly events: EventsService,
    private readonly levels: AccountLevelService,
  ) {}
  @Get()
  async list(
    @Req() r: AdminRequest,
    @Query('q') raw?: string,
    @Query('page') requested?: string,
  ) {
    const term = parse(z.string().trim().max(90), raw ?? '');
    const page = parse(
      z.coerce.number().int().min(1).max(1000000),
      requested ?? '1',
    );
    const perPage = 20;
    const filter = ` and ($1='' or u.id=$1 or starts_with(u.number::text,$1) or strpos(lower(u.display_name),lower($1))>0)`;
    const count = await one<{ total: number }>(
      this.db,
      'select count(*)::int as total from users u where not u.official ' +
        filter,
      [term],
    );
    const rows = await this.db.query<UserRow>(
      `select ${profile} ${fromUsers} ${filter}
   order by (u.number::text=$1 or u.id=$1) desc,u.created_at desc,u.id limit $3 offset $4`,
      [term, r.admin.scopes.includes('points'), perPage, (page - 1) * perPage],
    );
    const data = rows.rows.map((row) => ({
      ...row,
      restricted: this.flags
        .listUserRestrictions(row.id)
        .some(
          (item) =>
            !item.expiresAt || new Date(item.expiresAt).getTime() > Date.now(),
        ),
    }));
    return { data, total: count.total, page, perPage };
  }
  @Get(':id/xp')
  async xp(@Req() r: AdminRequest, @Param('id') raw: string) {
    if (!r.admin.root && !r.admin.scopes.includes('levels'))
      throw new BadRequestException('当前账号没有经验流水权限');
    const id = parse(userKey, raw);
    const result = await this.db.query(
      `select event_id as "eventId",source,amount,metadata,actor,created_at as "createdAt"
       from account_xp_events where user_id=$1 order by created_at desc limit 100`,
      [id],
    );
    return { data: result.rows };
  }
  @Get(':id')
  async detail(@Req() r: AdminRequest, @Param('id') id: string) {
    const user = await one<UserRow>(
      this.db,
      `select ${profile} ${fromUsers} and u.id=$1`,
      [parse(userKey, id), r.admin.scopes.includes('points')],
      '账号不存在',
    );
    return { user, restrictions: this.flags.listUserRestrictions(user.id) };
  }
  @Post(':id/xp')
  async adjustXp(
    @Req() r: AdminRequest,
    @Param('id') raw: string,
    @Body() body: unknown,
  ) {
    if (!r.admin.root && !r.admin.scopes.includes('levels'))
      throw new BadRequestException('当前账号没有经验调整权限');
    const id = parse(userKey, raw);
    const b = parse(
      z
        .object({
          amount: z
            .number()
            .int()
            .min(-100000)
            .max(100000)
            .refine((v) => v !== 0),
          reason: short(160),
        })
        .strict(),
      body,
    );
    const result = await this.db.transaction(async (tx) => {
      const state = await this.levels.adjust(tx, {
        eventId: randomUUID(),
        userId: id,
        source: 'admin.manual',
        amount: b.amount,
        reason: b.reason,
        actor: r.admin.id,
      });
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('account_xp',$1,$2,$3)",
        [id, r.admin.id, { amount: b.amount, reason: b.reason, ...state }],
      );
      return state;
    });
    await this.events.friends(id);
    return { ok: true, ...result };
  }
  @Post(':id/level')
  async setLevel(
    @Req() r: AdminRequest,
    @Param('id') raw: string,
    @Body() body: unknown,
  ) {
    const id = parse(userKey, raw);
    const actor = r.admin.id;
    if (actor === id) throw new BadRequestException('不能调整自己的等级');
    const b = parse(
      z
        .object({
          previous: z.number().int().nonnegative(),
          level: z.number().int().min(1).max(100),
          reason: short(160),
        })
        .strict(),
      body,
    );
    if (b.previous === b.level) throw new BadRequestException('等级未变更');
    const result = await this.db.transaction(async (tx) => {
      const state = await this.levels.setLevel(tx, {
        eventId: randomUUID(),
        userId: id,
        source: 'admin.level',
        expectedLevel: b.previous,
        level: b.level,
        reason: b.reason,
        actor,
      });
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('level',$1,$2,$3)",
        [id, actor, { ...b, ...state }],
      );
      return { ok: true, ...state };
    });
    await this.events.friends(id);
    return result;
  }
}
