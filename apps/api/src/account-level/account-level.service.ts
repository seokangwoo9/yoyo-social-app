import { BadRequestException, Injectable } from '@nestjs/common';
import type { PoolClient } from 'pg';
import { emitNotice } from '../social/notice-engine';
import { DatabaseService } from '../database/database.service';

export type AccountXpState = { xp: number; level: number };

type AwardInput = {
  eventId: string;
  userId: string;
  source: string;
  metadata?: Record<string, unknown>;
  actor?: string;
};

type RuleRow = {
  key: string;
  xp: number;
  dailyLimit: number | null;
  enabled: boolean;
};

@Injectable()
export class AccountLevelService {
  constructor(private readonly db: DatabaseService) {}

  async award(tx: PoolClient, input: AwardInput): Promise<AccountXpState> {
    const eventId = input.eventId.trim();
    if (!eventId || eventId.length > 250)
      throw new BadRequestException('经验事件编号无效');

    const user = await this.user(tx, input.userId);
    if (!user) return { xp: 0, level: 1 };

    const global = await tx.query<{ enabled: boolean }>(
      'select enabled from account_level_settings where singleton=true',
    );
    if (global.rows[0]?.enabled === false) return user;

    const rule = await this.rule(tx, input.source);
    if (!rule?.enabled || rule.xp <= 0) return user;

    let amount = rule.xp;
    if (rule.dailyLimit !== null) {
      const used = await tx.query<{ total: number }>(
        `select coalesce(sum(amount),0)::int as total from account_xp_events
         where user_id=$1 and source=$2 and created_at>=current_date`,
        [input.userId, input.source],
      );
      amount = Math.min(
        amount,
        Math.max(0, rule.dailyLimit - used.rows[0].total),
      );
      if (!amount) return user;
    }

    const inserted = await tx.query(
      `insert into account_xp_events(event_id,user_id,source,amount,metadata,actor)
       values($1,$2,$3,$4,$5::jsonb,$6)
       on conflict(event_id) do nothing returning event_id`,
      [
        eventId,
        input.userId,
        input.source,
        amount,
        JSON.stringify(input.metadata ?? {}),
        input.actor ?? 'system',
      ],
    );
    if (!inserted.rowCount) return user;
    const updated = await tx.query<{ xp: number }>(
      `update users set account_xp=account_xp+$2 where id=$1 returning account_xp::int as xp`,
      [input.userId, amount],
    );
    return this.advance(
      tx,
      input.userId,
      updated.rows[0].xp,
      user.level,
      eventId,
    );
  }

  async adjust(
    tx: PoolClient,
    input: AwardInput & { amount: number; reason: string },
  ): Promise<AccountXpState> {
    if (!Number.isInteger(input.amount) || input.amount === 0)
      throw new BadRequestException('经验调整数量不能为零');
    const reason = input.reason.trim();
    if (!reason || reason.length > 160)
      throw new BadRequestException('请填写经验调整原因');
    const user = await this.user(tx, input.userId);
    if (!user) throw new BadRequestException('账号不可用');
    const target = Math.max(0, user.xp + input.amount);
    const applied = target - user.xp;
    const inserted = await tx.query(
      `insert into account_xp_events(event_id,user_id,source,amount,metadata,actor)
       values($1,$2,'admin.manual',$3,$4::jsonb,$5)
       on conflict(event_id) do nothing returning event_id`,
      [
        input.eventId,
        input.userId,
        applied,
        JSON.stringify({ reason }),
        input.actor ?? 'system',
      ],
    );
    if (!inserted.rowCount) return user;
    await tx.query('update users set account_xp=$2 where id=$1', [
      input.userId,
      target,
    ]);
    const next = await this.advance(
      tx,
      input.userId,
      target,
      user.level,
      input.eventId,
    );
    return next;
  }

  async setLevel(
    tx: PoolClient,
    input: AwardInput & {
      expectedLevel: number;
      level: number;
      reason: string;
    },
  ): Promise<AccountXpState & { notified: number }> {
    const reason = input.reason.trim();
    if (!reason || reason.length > 160)
      throw new BadRequestException('请填写等级调整原因');
    const user = await this.user(tx, input.userId);
    if (!user) throw new BadRequestException('账号不可用');
    if (user.level !== input.expectedLevel)
      throw new BadRequestException('账号等级已变化，请刷新确认');
    const settings = await tx.query<{ maxLevel: number }>(
      'select max_level as "maxLevel" from account_level_settings where singleton=true',
    );
    const maxLevel = settings.rows[0]?.maxLevel ?? 100;
    if (input.level < 1 || input.level > maxLevel)
      throw new BadRequestException(
        `目标等级必须在 Lv.1 至 Lv.${maxLevel} 之间`,
      );
    const threshold = await tx.query<{ xp: number }>(
      'select required_xp::int as xp from account_level_rules where level=$1',
      [input.level],
    );
    if (!threshold.rowCount)
      throw new BadRequestException('目标等级门槛不存在');
    const targetXp = threshold.rows[0].xp;
    const amount = targetXp - user.xp;
    const inserted = await tx.query(
      `insert into account_xp_events(event_id,user_id,source,amount,metadata,actor)
       values($1,$2,'admin.level',$3,$4::jsonb,$5)
       on conflict(event_id) do nothing returning event_id`,
      [
        input.eventId,
        input.userId,
        amount,
        JSON.stringify({
          reason,
          previousLevel: user.level,
          level: input.level,
        }),
        input.actor ?? 'system',
      ],
    );
    if (!inserted.rowCount) return { ...user, notified: 0 };
    await tx.query(
      'update users set account_level=$2,account_xp=$3 where id=$1',
      [input.userId, input.level, targetXp],
    );
    const notified =
      input.level > user.level
        ? await emitNotice(tx, {
            event: 'account.level_up',
            source: `account-level:${input.eventId}:${input.level}`,
            recipient: input.userId,
            data: { previous: user.level, level: input.level },
          })
        : 0;
    return { xp: targetXp, level: input.level, notified };
  }

  async revokeAward(
    tx: PoolClient,
    originalEventId: string,
    reason: string,
    actor = 'system',
  ): Promise<void> {
    const original = await tx.query<{
      userId: string;
      amount: number;
      source: string;
    }>(
      `select user_id as "userId",amount,source from account_xp_events
       where event_id=$1 and amount>0 and source in ('space.post','story.post','comment.received')`,
      [originalEventId],
    );
    const award = original.rows[0];
    if (!award) return;
    const inserted = await tx.query(
      `insert into account_xp_events(event_id,user_id,source,amount,metadata,actor)
       values($1,$2,$3,$4,$5::jsonb,$6)
       on conflict(event_id) do nothing returning event_id`,
      [
        `revoke:${originalEventId}`,
        award.userId,
        `revoke.${award.source}`,
        -award.amount,
        JSON.stringify({ originalEventId, reason }),
        actor,
      ],
    );
    if (!inserted.rowCount) return;
    await tx.query(
      'update users set account_xp=greatest(0,account_xp-$2) where id=$1',
      [award.userId, award.amount],
    );
  }

  private async user(
    tx: PoolClient,
    id: string,
  ): Promise<AccountXpState | null> {
    const result = await tx.query<{
      xp: number;
      level: number;
      official: boolean;
      suspended: boolean;
    }>(
      `select account_xp::int as xp,account_level as level,official,
       suspended_at is not null as suspended from users where id=$1 for update`,
      [id],
    );
    const row = result.rows[0];
    if (!row || row.official || row.suspended) return null;
    return { xp: row.xp, level: row.level };
  }

  private async rule(tx: PoolClient, key: string) {
    const result = await tx.query<RuleRow>(
      `select key,xp,daily_limit as "dailyLimit",enabled from account_xp_rules where key=$1`,
      [key],
    );
    return result.rows[0];
  }

  private async advance(
    tx: PoolClient,
    userId: string,
    xp: number,
    current: number,
    source: string,
  ): Promise<AccountXpState> {
    const settings = await tx.query<{ maxLevel: number; enabled: boolean }>(
      `select max_level as "maxLevel",enabled from account_level_settings where singleton=true`,
    );
    if (settings.rows[0]?.enabled === false) return { xp, level: current };
    const maxLevel = settings.rows[0]?.maxLevel ?? 100;
    const rules = await tx.query<{ level: number; requiredXp: number }>(
      `select level,required_xp::int as "requiredXp" from account_level_rules
       where level>$1 and level<=$2 and required_xp<= $3 order by level desc limit 1`,
      [current, maxLevel, xp],
    );
    const next = Math.max(current, rules.rows[0]?.level ?? current);
    if (next > current) {
      await tx.query(
        'update users set account_level=$2 where id=$1 and account_level=$3',
        [userId, next, current],
      );
      await emitNotice(tx, {
        event: 'account.level_up',
        source: `account-level:${source}:${next}`,
        recipient: userId,
        data: { previous: current, level: next },
      });
    }
    return { xp, level: next };
  }
}
