import {
  BadRequestException,
  ForbiddenException,
  NotFoundException,
} from '@nestjs/common';
import type { QueryResultRow } from 'pg';
import { z } from 'zod';
import type { DatabaseService } from './database/database.service';

export type Sql = Pick<DatabaseService, 'query'>;
export const userKey = z.string().regex(/^[A-Za-z0-9_-]{1,90}$/, '无效的账号');
export const short = (max: number) =>
  z.string().trim().min(1, '内容不能为空').max(max, '内容太长');
export const clientKey = z
  .string()
  .regex(/^[a-zA-Z0-9_=-]{8,100}$/, '请求编号无效')
  .optional();

export function parse<T>(schema: z.ZodType<T>, raw: unknown): T {
  const result = schema.safeParse(raw);
  if (!result.success) {
    const message = result.error.issues[0]?.message;
    throw new BadRequestException(
      message && /[\u4e00-\u9fa5]/.test(message)
        ? message
        : '输入内容有误，请检查后再试',
    );
  }
  return result.data;
}

export async function one<T extends QueryResultRow = { id: string }>(
  db: Sql,
  query: string,
  values: unknown[],
  error = '记录不存在或已删除',
): Promise<T> {
  const result = await db.query<T>(query, values);
  if (!result.rowCount) throw new NotFoundException(error);
  return result.rows[0];
}

export async function assertAllowed(db: Sql, id: string, peer: string) {
  const result = await db.query(
    'select 1 from users where id=$2 and suspended_at is null and not blocked($1,$2)',
    [id, peer],
  );
  if (!result.rowCount) throw new ForbiddenException('对方暂时无法接收请求');
}

export async function notify(
  db: Sql,
  recipient: string,
  actor: string,
  kind: string,
  target: string,
  body: string,
) {
  if (recipient === actor) return;
  await db.query(
    'insert into events(recipient,actor,kind,target,body) values($1,$2,$3,$4,$5)',
    [recipient, actor, kind, target, body],
  );
}
