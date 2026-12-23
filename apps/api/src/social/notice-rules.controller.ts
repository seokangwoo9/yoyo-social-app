import {
  Body,
  Controller,
  Get,
  Post,
  Patch,
  Param,
  UseGuards,
  Headers,
  ConflictException,
  BadRequestException,
} from '@nestjs/common';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { DevAdminGuard } from '../feature-flags/dev-admin.guard';
import { one, parse } from '../common';
import { attachment } from './notice-engine';
import {
  checkValues,
  commonFields,
  findEvent,
  matchRule,
  newEvent,
  renderRule,
  ruleFields,
  ruleInput,
  validateRule,
  variables,
  type SavedRule,
} from './notice-rules';

@Controller('admin/official')
@UseGuards(DevAdminGuard)
export class NoticeRulesController {
  constructor(private readonly db: DatabaseService) {}
  @Get('templates')
  async list() {
    const events = await this.db.query(
      'select key,name,fields,builtin from notice_event_types order by builtin desc,created_at,key',
    );
    const rules = await this.db
      .query(`select ${ruleFields},updated_at as "updatedAt",
    (select count(*)::int from notice_batches b where b.template=t.id) as sent from notice_templates t order by updated_at desc,id`);
    return { data: rules.rows, events: events.rows, common: commonFields };
  }
  @Post('events')
  async register(
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor: string,
  ) {
    const event = parse(newEvent, raw);
    return this.db.transaction(async (tx) => {
      const added = await tx.query(
        'insert into notice_event_types(key,name,fields) values($1,$2,$3::jsonb) on conflict do nothing',
        [event.key, event.name, JSON.stringify(event.fields)],
      );
      if (!added.rowCount) throw new ConflictException('该事件标识已被使用');
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('template',$1,$2,$3)",
        [event.key, actor, { reason: '登记事件 ' + event.name }],
      );
      return { ok: true };
    });
  }
  @Post('preview')
  async preview(@Body() raw: unknown) {
    const { rule, values } = parse(
      z.object({ rule: ruleInput, values: variables }).strict(),
      raw,
    );
    const event = await findEvent(this.db, rule.event);
    validateRule(rule, event);
    checkValues([...commonFields, ...event.fields], values);
    await attachment(this.db, rule.image);
    return { matches: matchRule(rule, values), ...renderRule(rule, values) };
  }
  @Post('templates')
  create(@Body() raw: unknown, @Headers('x-admin-actor') actor: string) {
    return this.save(null, actor, raw);
  }
  @Patch('templates/:id')
  change(
    @Param('id') id: string,
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor: string,
  ) {
    return this.save(parse(z.uuid(), id), actor, raw);
  }
  private save(id: string | null, actor: string, raw: unknown) {
    const rule = parse(ruleInput, raw);
    return this.db.transaction(async (tx) => {
      const event = await findEvent(tx, rule.event);
      validateRule(rule, event);
      await attachment(tx, rule.image);
      const params = [
        rule.name,
        rule.event,
        rule.mode,
        JSON.stringify(rule.conditions),
        rule.title,
        rule.body,
        rule.image,
        rule.enabled,
        actor,
      ];
      if (id && !rule.version)
        throw new BadRequestException('请刷新后重新编辑');
      const saved = await tx.query<SavedRule>(
        id
          ? `update notice_templates set name=$1,event=$2,mode=$3,conditions=$4::jsonb,title=$5,body=$6,image=$7,enabled=$8,actor=$9,updated_at=clock_timestamp(),version=version+1
       where id=$10 and version=$11 returning ${ruleFields}`
          : `insert into notice_templates(name,event,mode,conditions,title,body,image,enabled,actor) values($1,$2,$3,$4::jsonb,$5,$6,$7,$8,$9) returning ${ruleFields}`,
        id ? [...params, id, rule.version] : params,
      );
      if (!saved.rowCount)
        throw new ConflictException('模板已被其他管理员修改，请刷新');
      const row = saved.rows[0];
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('template',$1,$2,$3)",
        [
          row.id,
          actor,
          {
            reason:
              (id ? '更新' : '新建') +
              row.name +
              (row.enabled ? ' · 已启用' : ' · 已停用'),
            event: row.event,
            version: row.version,
          },
        ],
      );
      return row;
    });
  }
  @Post('templates/:id/remove')
  remove(
    @Param('id') key: string,
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor: string,
  ) {
    const id = parse(z.uuid(), key);
    const { version } = parse(
      z.object({ version: z.number().int().positive() }).strict(),
      raw,
    );
    return this.db.transaction(async (tx) => {
      const prior = await one<{
        name: string;
        enabled: boolean;
        version: number;
      }>(
        tx,
        'select name,enabled,version from notice_templates where id=$1 for update',
        [id],
      );
      if (prior.enabled || version !== prior.version)
        throw new ConflictException('请先停用模板并核对版本');
      await tx.query('delete from notice_templates where id=$1', [id]);
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('template',$1,$2,$3)",
        [id, actor, { reason: '删除模板 ' + prior.name }],
      );
      return { ok: true };
    });
  }
}
