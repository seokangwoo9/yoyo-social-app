import { BadRequestException } from '@nestjs/common';
import { z } from 'zod';
import { one, short, type Sql } from '../common';

const identifier = z
  .string()
  .trim()
  .regex(
    /^[a-zA-Z][a-zA-Z0-9_]{0,39}$/,
    '变量名以英文字母开头，仅支持字母、数字、下划线',
  );
export const eventKey = z
  .string()
  .trim()
  .regex(
    /^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$/,
    '事件标识应为英文小写，按模块和动作分段，如 order.completed',
  )
  .max(80);
const field = z
  .object({
    key: identifier,
    name: short(24),
    type: z.enum(['text', 'number', 'boolean']),
  })
  .strict();
export type Field = z.infer<typeof field>;
export type EventType = {
  key: string;
  name: string;
  fields: Field[];
  builtin: boolean;
};
export const commonFields: Field[] = [
  { key: 'name', name: '用户昵称', type: 'text' },
  { key: 'number', name: 'YOYO 号', type: 'text' },
  { key: 'balance', name: '钻石余额', type: 'number' },
  { key: 'accountLevel', name: '账号等级', type: 'number' },
];
export const newEvent = z
  .object({
    key: eventKey,
    name: short(32),
    fields: z.array(field).max(20),
  })
  .strict()
  .refine((v) => {
    const fields = [...commonFields, ...v.fields];
    return (
      fields.every((f) => !(f.key in Object.prototype)) &&
      new Set(fields.map((f) => f.key)).size === fields.length &&
      new Set(fields.map((f) => f.name)).size === fields.length
    );
  }, '变量名和显示名称不能重复或使用保留字');
const scalar = z.union([z.number().finite(), z.string().max(500), z.boolean()]);
export const variables = z.record(identifier, scalar);
export type Values = z.infer<typeof variables>;
const condition = z
  .object({
    field: identifier,
    op: z.enum([
      'eq',
      'ne',
      'gt',
      'gte',
      'lt',
      'lte',
      'contains',
      'startsWith',
    ]),
    value: scalar,
  })
  .strict();
export const ruleInput = z
  .object({
    name: short(48),
    event: eventKey,
    enabled: z.boolean(),
    mode: z.enum(['all', 'any']),
    conditions: z.array(condition).max(12),
    title: short(80),
    body: z.string().trim().max(5000),
    image: z.uuid().nullable().default(null),
    version: z.number().int().positive().optional(),
  })
  .strict()
  .refine((v) => v.body || v.image, '请填写通知正文或上传图片');
export type Rule = z.infer<typeof ruleInput>;
export type SavedRule = Rule & { id: string; version: number };
export const ruleFields =
  'id,name,event,enabled,mode,conditions,title,body,image,version';

export async function findEvent(db: Sql, key: string) {
  return one<EventType>(
    db,
    'select key,name,fields,builtin from notice_event_types where key=$1',
    [key],
    '请先登记业务事件',
  );
}
const placeholder = /\{\{\s*([a-zA-Z][a-zA-Z0-9_]*)\s*\}\}/g;
export function validateRule(rule: Rule, event: EventType) {
  const fields = [...commonFields, ...event.fields];
  for (const term of rule.conditions) {
    const f = fields.find((v) => v.key === term.field);
    if (
      !f ||
      typeof term.value !== (f.type === 'text' ? 'string' : f.type) ||
      (typeof term.value === 'string' && !term.value.trim()) ||
      (!['eq', 'ne'].includes(term.op) &&
        (['contains', 'startsWith'].includes(term.op)
          ? f.type !== 'text'
          : f.type !== 'number'))
    )
      throw new BadRequestException('请检查条件中的字段、比较方式和数值类型');
  }
  for (const source of [rule.title, rule.body]) {
    const stripped = source.replace(placeholder, (_, key: string) => {
      if (!fields.some((f) => f.key === key))
        throw new BadRequestException('未知变量 ' + key);
      return '';
    });
    if (stripped.includes('{{') || stripped.includes('}}'))
      throw new BadRequestException('请检查变量格式，例如 {{name}}');
  }
}

export function matchRule(rule: Rule, values: Values) {
  const flags = rule.conditions.map(({ field, op, value }) => {
    if (!Object.hasOwn(values, field)) return false;
    const actual = values[field];
    if (typeof actual !== typeof value) return false;
    switch (op) {
      case 'eq':
        return actual === value;
      case 'ne':
        return actual !== value;
      case 'contains':
        return typeof actual === 'string' && actual.includes(String(value));
      case 'startsWith':
        return typeof actual === 'string' && actual.startsWith(String(value));
      case 'gt':
        return actual > value;
      case 'lt':
        return actual < value;
      case 'gte':
        return actual >= value;
      case 'lte':
        return actual <= value;
    }
  });
  return (
    !flags.length ||
    (rule.mode === 'any' ? flags.some(Boolean) : flags.every(Boolean))
  );
}

export function renderRule(rule: Rule, values: Values) {
  function fill(source: string, limit: number) {
    const text = source.replace(placeholder, (_, key: string) => {
      if (!Object.hasOwn(values, key))
        throw new BadRequestException('预览缺少变量 ' + key);
      const value = values[key];
      return typeof value === 'boolean' ? (value ? '是' : '否') : String(value);
    });
    const chars = Array.from(text);
    return chars.length > limit
      ? chars.slice(0, limit - 1).join('') + '…'
      : text;
  }
  return {
    title: fill(rule.title, 80),
    body: fill(rule.body, 5000),
    image: rule.image,
  };
}

export function checkValues(fields: Field[], values: Values) {
  for (const f of fields) {
    if (
      !Object.hasOwn(values, f.key) ||
      typeof values[f.key] !== (f.type === 'text' ? 'string' : f.type)
    )
      throw new BadRequestException('请检查事件字段「' + f.name + '」');
  }
}
