import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Headers,
  Patch,
  Post,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { one, parse } from '../common';
import { DevAdminGuard } from '../feature-flags/dev-admin.guard';
import { DatabaseService } from '../database/database.service';

const level = z.object({
  level: z.number().int().min(1).max(100),
  requiredXp: z.number().int().nonnegative(),
});
const xpRule = z.object({
  key: z.string().regex(/^[a-z][a-z0-9_.-]{1,60}$/),
  label: z.string().trim().min(1).max(40),
  xp: z.number().int().nonnegative().max(100000),
  dailyLimit: z.number().int().nonnegative().nullable(),
  enabled: z.boolean(),
});
const config = z.object({
  maxLevel: z.number().int().min(1).max(100),
  enabled: z.boolean(),
  levels: z.array(level).length(100),
  rules: z.array(xpRule).min(1).max(30),
});

function validateConfig(input: z.infer<typeof config>) {
  const sorted = [...input.levels].sort((a, b) => a.level - b.level);
  if (
    sorted.some((row, index) => row.level !== index + 1) ||
    sorted[0].requiredXp !== 0 ||
    sorted.some(
      (row, index) =>
        index > 0 && row.requiredXp < sorted[index - 1].requiredXp,
    )
  )
    throw new BadRequestException('等级门槛必须从 Lv.1 开始并保持递增');
  const unique = new Set(input.rules.map((rule) => rule.key));
  if (unique.size !== input.rules.length)
    throw new BadRequestException('经验规则标识不能重复');
  return input;
}

@Controller('admin/levels')
@UseGuards(DevAdminGuard)
export class AccountLevelController {
  constructor(private readonly db: DatabaseService) {}

  @Get()
  async list() {
    const [settings, levels, rules] = await Promise.all([
      one<{ maxLevel: number; enabled: boolean; version: number }>(
        this.db,
        'select max_level as "maxLevel",enabled,version from account_level_settings where singleton=true',
        [],
      ),
      this.db.query<{ level: number; requiredXp: number }>(
        'select level,required_xp::int as "requiredXp" from account_level_rules order by level',
      ),
      this.db.query<{
        key: string;
        label: string;
        xp: number;
        dailyLimit: number | null;
        enabled: boolean;
      }>(
        'select key,label,xp,daily_limit as "dailyLimit",enabled from account_xp_rules order by key',
      ),
    ]);
    return { settings, levels: levels.rows, rules: rules.rows };
  }

  @Get('history')
  async history() {
    const result = await this.db.query(
      `select version,"max_level" as "maxLevel",enabled,status,actor,created_at as "createdAt"
       from account_level_rule_versions order by version desc limit 30`,
    );
    return { data: result.rows };
  }

  @Post('preview')
  async preview(@Body() raw: unknown) {
    const input = validateConfig(parse(config, raw));
    const current = await this.list();
    const currentLevels = new Map(
      current.levels.map((row) => [Number(row.level), Number(row.requiredXp)]),
    );
    const changedLevels = input.levels.filter(
      (row) => currentLevels.get(row.level) !== row.requiredXp,
    ).length;
    const currentRules = new Map(
      current.rules.map((row) => [
        row.key,
        JSON.stringify({
          label: row.label,
          xp: Number(row.xp),
          dailyLimit: row.dailyLimit === null ? null : Number(row.dailyLimit),
          enabled: row.enabled,
        }),
      ]),
    );
    const changedRules = input.rules.filter(
      (row) =>
        currentRules.get(row.key) !==
        JSON.stringify({
          label: row.label,
          xp: row.xp,
          dailyLimit: row.dailyLimit,
          enabled: row.enabled,
        }),
    ).length;
    return {
      ok: true,
      changedLevels,
      changedRules,
      maxLevelChanged: input.maxLevel !== Number(current.settings.maxLevel),
      enabledChanged: input.enabled !== current.settings.enabled,
    };
  }

  @Patch()
  async save(@Body() raw: unknown, @Headers('x-admin-actor') actor: string) {
    const input = parse(
      config.extend({ version: z.number().int().positive() }).strict(),
      raw,
    );
    validateConfig(input);
    return this.db.transaction(async (tx) => {
      const settings = await tx.query(
        `update account_level_settings set max_level=$1,enabled=$2,version=version+1,updated_at=now()
         where singleton=true and version=$3 returning max_level as "maxLevel",enabled,version`,
        [input.maxLevel, input.enabled, input.version],
      );
      if (!settings.rowCount)
        throw new BadRequestException('规则已被其他管理员修改，请刷新后重试');
      for (const row of input.levels)
        await tx.query(
          'update account_level_rules set required_xp=$2,updated_at=now() where level=$1',
          [row.level, row.requiredXp],
        );
      for (const row of input.rules)
        await tx.query(
          `insert into account_xp_rules(key,label,xp,daily_limit,enabled,updated_at)
           values($1,$2,$3,$4,$5,now())
           on conflict(key) do update set label=excluded.label,xp=excluded.xp,daily_limit=excluded.daily_limit,enabled=excluded.enabled,updated_at=now()`,
          [row.key, row.label, row.xp, row.dailyLimit, row.enabled],
        );
      const saved = settings.rows[0] as {
        maxLevel: number;
        enabled: boolean;
        version: number;
      };
      await tx.query(
        `insert into account_level_rule_versions(version,max_level,enabled,levels,rules,actor)
         values($1,$2,$3,$4::jsonb,$5::jsonb,$6)`,
        [
          saved.version,
          saved.maxLevel,
          saved.enabled,
          JSON.stringify(input.levels),
          JSON.stringify(input.rules),
          actor,
        ],
      );
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('account_level_rules','account-level',$1,$2)",
        [actor, { maxLevel: input.maxLevel, rules: input.rules.length }],
      );
      return { ok: true, settings: settings.rows[0] };
    });
  }

  @Post('rollback')
  async rollback(
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor: string,
  ) {
    const input = parse(
      z
        .object({
          version: z.number().int().positive(),
          currentVersion: z.number().int().positive(),
        })
        .strict(),
      raw,
    );
    return this.db.transaction(async (tx) => {
      const snapshot = await one<{
        maxLevel: number;
        enabled: boolean;
        levels: Array<{ level: number; requiredXp: number }>;
        rules: Array<{
          key: string;
          label: string;
          xp: number;
          dailyLimit: number | null;
          enabled: boolean;
        }>;
      }>(
        tx,
        `select max_level as "maxLevel",enabled,levels,rules from account_level_rule_versions where version=$1`,
        [input.version],
        '找不到该等级规则版本',
      );
      const settings = await tx.query(
        `update account_level_settings set max_level=$1,enabled=$2,version=version+1,updated_at=now()
         where singleton=true and version=$3 returning max_level as "maxLevel",enabled,version`,
        [snapshot.maxLevel, snapshot.enabled, input.currentVersion],
      );
      if (!settings.rowCount)
        throw new BadRequestException('规则已被其他管理员修改，请刷新后重试');
      await tx.query('delete from account_level_rules');
      for (const row of snapshot.levels)
        await tx.query(
          'insert into account_level_rules(level,required_xp) values($1,$2)',
          [row.level, row.requiredXp],
        );
      await tx.query('delete from account_xp_rules');
      for (const row of snapshot.rules)
        await tx.query(
          'insert into account_xp_rules(key,label,xp,daily_limit,enabled) values($1,$2,$3,$4,$5)',
          [row.key, row.label, row.xp, row.dailyLimit, row.enabled],
        );
      const saved = settings.rows[0] as {
        maxLevel: number;
        enabled: boolean;
        version: number;
      };
      await tx.query(
        `insert into account_level_rule_versions(version,max_level,enabled,levels,rules,status,actor)
         values($1,$2,$3,$4::jsonb,$5::jsonb,'rolled_back',$6)`,
        [
          saved.version,
          saved.maxLevel,
          saved.enabled,
          JSON.stringify(snapshot.levels),
          JSON.stringify(snapshot.rules),
          actor,
        ],
      );
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('account_level_rollback','account-level',$1,$2)",
        [
          actor,
          {
            from: input.currentVersion,
            to: input.version,
            saved: saved.version,
          },
        ],
      );
      return { ok: true, settings: saved };
    });
  }
}
