import { adjustmentPreview, emitNotice } from './notice-engine';
import {
  BadRequestException,
  Body,
  ConflictException,
  Controller,
  Get,
  Headers,
  Param,
  Patch,
  Post,
  UseGuards,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { DatabaseService, pointsEnabled } from '../database/database.service';
import { one, parse, short, userKey } from '../common';
import { DevAdminGuard } from '../feature-flags/dev-admin.guard';
import { assertVersion, record } from './content-write';
import { EventsService } from './events.service';

const config = z
  .object({
    carouselSeconds: z.union([z.literal(0), z.number().int().min(3).max(60)]),
    about: z.string().trim().max(4000),
    help: z.string().trim().max(4000),
    tabs: z.array(z.enum(['messages', 'contacts', 'space'])).length(3),
  })
  .strict();
const save = z
  .object({
    version: z.number().int().positive(),
    config,
    officialName: short(24),
    officialBio: z.string().trim().max(120),
  })
  .strict();
const change = z
  .object({
    clientId: z.uuid(),
    amount: z
      .number()
      .int()
      .min(-1000000)
      .max(1000000)
      .refine((n) => n !== 0),
    expectedBalance: z.number().int().nonnegative(),
    expectedNotices: z
      .array(z.object({ id: z.uuid(), version: z.number().int().positive() }))
      .optional(),
    reason: short(160),
  })
  .strict();

@Controller('admin')
@UseGuards(DevAdminGuard)
export class OperationsController {
  constructor(
    private readonly db: DatabaseService,
    private readonly events: EventsService,
  ) {}
  @Get('config')
  async settings() {
    const result = await one<{
      version: number;
      config: Record<string, unknown>;
      officialName: string;
      officialBio: string;
    }>(
      this.db,
      `select version,config,display_name as "officialName",bio as "officialBio"
      from operation_settings cross join users where users.id='official-yoyo'`,
      [],
    );
    const rawTabs = Array.isArray(result.config.tabs)
      ? result.config.tabs
          .map((tab) =>
            tab === 'rooms' || tab === 'feed' ? 'space' : String(tab),
          )
          .filter((tab): tab is 'messages' | 'contacts' | 'space' =>
            ['messages', 'contacts', 'space'].includes(tab),
          )
      : [];
    const tabs = [
      'messages',
      ...rawTabs.filter((tab) => tab !== 'messages'),
      'contacts',
      'space',
    ]
      .filter((tab, index, all) => all.indexOf(tab) === index)
      .slice(0, 3);
    return { ...result, config: { ...result.config, tabs } };
  }
  @Patch('config')
  async configure(
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor: string,
  ) {
    const b = parse(save, raw);
    const c = b.config;
    if (c.tabs[0] !== 'messages' || new Set(c.tabs).size !== 3)
      throw new BadRequestException('请检查底部导航顺序');
    await this.db.transaction(async (tx) => {
      const existing = await one<{ version: number }>(
        tx,
        'select version from operation_settings for update',
        [],
      );
      assertVersion(existing.version, b.version);
      await tx.query(
        'update operation_settings set config=$1,version=version+1',
        [c],
      );
      await tx.query(
        "update users set display_name=$1,bio=$2 where id='official-yoyo'",
        [b.officialName, b.officialBio],
      );
      await tx.query(
        `update threads set title=$1 where kind='direct' and exists(select 1 from participants p where p.chat=threads.id and p.member='official-yoyo')`,
        [b.officialName],
      );
      await record(tx, actor, 'config', 'app', '更新运营配置', 'published', b);
    });
    this.events.contentChanged();
    return { ok: true };
  }
  @Get('points')
  async rules() {
    return {
      ...(await one<{ signup: number }>(
        this.db,
        'select signup_points as signup from operation_settings',
        [],
      )),
      enabled: pointsEnabled,
    };
  }
  @Patch('points')
  async signup(@Body() raw: unknown, @Headers('x-admin-actor') actor: string) {
    const b = parse(
      z
        .object({
          signup: z.number().int().min(0).max(1000000),
          previous: z.number().int().nonnegative(),
        })
        .strict(),
      raw,
    );
    await this.db.transaction(async (tx) => {
      const updated = await tx.query(
        'update operation_settings set signup_points=$1 where signup_points=$2',
        [b.signup, b.previous],
      );
      if (!updated.rowCount)
        throw new ConflictException('初始钻石已变更，请刷新');
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('points','signup',$1,$2)",
        [actor, { reason: '注册赠送调整为 ' + b.signup, ...b }],
      );
    });
    return { ok: true };
  }
  @Get('points/:account')
  async ledger(@Param('account') account: string) {
    const user = await one<{
      id: string;
      name: string;
      number: string;
      coins: number;
    }>(
      this.db,
      `select u.id,u.number::text,u.display_name as name,w.coins from users u join wallets w on u.id=w.user_id
        where (u.id=$1 or u.number::text=$1) and not u.official`,
      [parse(userKey, account)],
      '没有找到该账号',
    );
    const rows = await this.db.query(
      `select id,kind,amount,created_at as time,coalesce(metadata->>'reason',metadata->>'name',metadata->>'kind') as note from ledger_entries where user_id=$1 order by created_at desc,id limit 100`,
      [user.id],
    );
    return { ...user, entries: rows.rows };
  }
  @Post('points/:id/preview')
  async preview(@Param('id') key: string, @Body() raw: unknown) {
    const { amount } = parse(
      z.object({ amount: z.number().int().min(-1000000).max(1000000) }),
      raw,
    );
    return adjustmentPreview(this.db, parse(userKey, key), amount);
  }
  @Post('points/:id')
  async adjust(
    @Param('id') key: string,
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor: string,
  ) {
    if (!pointsEnabled) throw new BadRequestException('未开启站内钻石');
    const id = parse(userKey, key);
    const b = parse(change, raw);
    if (id === actor) throw new BadRequestException('不能调整自己的钻石');
    const result = await this.db.transaction(async (tx) => {
      const { coins } = await one<{ coins: number }>(
        tx,
        `select coins from wallets w join users u on u.id=w.user_id
        where u.id=$1 and not u.official and u.suspended_at is null for update of w`,
        [id],
      );
      const prior = await tx.query<{
        amount: number;
        metadata: { actor: string; reason: string };
      }>(
        `select amount,metadata from ledger_entries
        where user_id=$1 and kind='adjustment' and metadata->>'clientId'=$2`,
        [id, b.clientId],
      );
      if (prior.rowCount) {
        const p = prior.rows[0];
        if (
          p.amount !== b.amount ||
          p.metadata.actor !== actor ||
          p.metadata.reason !== b.reason
        )
          throw new ConflictException('请求编号重复');
        return { coins };
      }
      if (b.expectedBalance !== coins)
        throw new ConflictException('余额有变动，请刷新后重新确认');
      if (coins + b.amount < 0 || coins + b.amount > 2147483647)
        throw new BadRequestException('调整后的钻石超出可用范围');
      if (b.expectedNotices) {
        await tx.query('lock table notice_templates in share mode');
        const { notices } = await adjustmentPreview(tx, id, b.amount);
        if (
          JSON.stringify(
            notices.map(({ id, version }) => ({ id, version })),
          ) !== JSON.stringify(b.expectedNotices)
        )
          throw new ConflictException('自动通知已变化，请重新预览');
      }
      const metadata = {
        clientId: b.clientId,
        actor,
        reason: b.reason,
        balance: coins + b.amount,
      };
      await tx.query('update wallets set coins=coins+$2 where user_id=$1', [
        id,
        b.amount,
      ]);
      await tx.query(
        "insert into ledger_entries(id,user_id,kind,amount,metadata) values($1,$2,'adjustment',$3,$4)",
        [randomUUID(), id, b.amount, metadata],
      );
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('points',$1,$2,$3)",
        [id, actor, { ...metadata, reason: b.amount + ' 钻石 · ' + b.reason }],
      );
      const notified = await emitNotice(tx, {
        event: 'wallet.adjusted',
        source: b.clientId,
        recipient: id,
        data: { amount: b.amount, quantity: Math.abs(b.amount) },
      });
      return { coins: coins + b.amount, notified };
    });
    this.events.send([id], 'sync', 'wallet');
    return result;
  }
}
