import {
  BadRequestException,
  ConflictException,
  NotFoundException,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import type { PoolClient } from 'pg';
import { one, parse, type Sql } from '../common';
import {
  checkValues,
  eventKey,
  findEvent,
  matchRule,
  renderRule,
  ruleFields,
  variables,
  type SavedRule,
  type Values,
} from './notice-rules';

export type Attachment = { id: string; width: number; height: number };
export async function attachment(db: Sql, image: string | null) {
  return image
    ? one<Attachment>(
        db,
        'select id,width,height from notice_images where id=$1',
        [image],
        '通知图片不存在',
      )
    : null;
}

type Dispatch = {
  id: string;
  actor: string;
  recipient: string | null;
  title: string;
  body: string;
  image: string | null;
  officialId?: string;
  rule?: SavedRule;
};
export async function dispatch(tx: PoolClient, data: Dispatch) {
  const { id, actor, recipient, title, body, image, rule } = data;
  const photo = await attachment(tx, image);
  const inserted = await tx.query(
    `insert into notice_batches(id,actor,recipient,official_id,title,body,image,event,template,template_name)
   values($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) on conflict do nothing`,
    [
      id,
      actor,
      recipient,
      data.officialId ?? 'official-yoyo',
      title,
      body,
      image,
      rule?.event,
      rule?.id,
      rule?.name,
    ],
  );
  if (!inserted.rowCount) {
    const same = await tx.query(
      `select id from notice_batches where id=$1 and actor=$2 and recipient is not distinct from $3
     and title=$4 and body=$5 and image is not distinct from $6 and event is null`,
      [id, actor, recipient, title, body, image],
    );
    if (!same.rowCount)
      throw new ConflictException('该请求编号已被使用，请重新确认');
    return { ids: [], duplicate: true };
  }
  const official = await one<{ id: string; name: string; avatar: string }>(
    tx,
    `select id,display_name as name, avatar_asset as avatar from users where id=coalesce($1,'official-yoyo') and official and suspended_at is null`,
    [data.officialId ?? null],
    '官方账号未配置',
  );
  const recipients = await tx.query<{ id: string }>(
    `select id from users where not official and suspended_at is null and ($1::text is null or id=$1) order by id`,
    [recipient],
  );
  const ids = recipients.rows.map((r) => r.id);
  if (recipient && !ids.length)
    throw new NotFoundException('收件账号不存在或已停用');
  // Freeze the recipient set once. A retried broadcast must not reach later signups.
  for (let index = 0; index < ids.length; index += 1000) {
    const group = ids.slice(index, index + 1000);
    await tx.query(
      `insert into threads(id,kind,title,avatar,service)
     select chat_key($4,u),'direct',$2,$3,true from unnest($1::text[]) u on conflict(id) do update set title=excluded.title,avatar=excluded.avatar,service=true`,
      [group, official.name, official.avatar, official.id],
    );
    await tx.query(
      `insert into participants(chat,member)
     select chat_key($2,u),m from unnest($1::text[]) u cross join lateral (values ($2), (u)) members(m)
     on conflict(chat,member) do nothing`,
      [group, official.id],
    );
    await tx.query(
      `insert into messages(chat,sender,kind,body,extra,client_id)
     select chat_key($5,u),$5,'text',$2,$3::jsonb,'official:'||$4::text||':'||u
      from unnest($1::text[]) u`,
      [
        group,
        body || '[图片]',
        {
          official: true,
          officialId: official.id,
          title,
          broadcastId: id,
          ...(photo
            ? {
                noticeImage: photo.id,
                noticeSize: { width: photo.width, height: photo.height },
              }
            : {}),
          ...(rule ? { event: rule.event } : {}),
        },
        id,
        official.id,
      ],
    );
  }
  await tx.query('update notice_batches set recipients=$2 where id=$1', [
    id,
    ids.length,
  ]);
  return { ids, duplicate: false };
}

async function context(db: Sql, id: string) {
  return (
    await db.query<{
      name: string;
      number: string;
      balance: number;
      accountLevel: number;
    }>(
      `select u.display_name as name,u.number::text,
   coalesce(w.coins,0) as balance,u.account_level as "accountLevel" from users u left join wallets w on u.id=w.user_id
   where u.id=$1 and not u.official and u.suspended_at is null`,
      [id],
    )
  ).rows[0];
}

export async function matchingRules(db: Sql, event: string, values: Values) {
  const rules = await db.query<SavedRule>(
    `select ${ruleFields} from notice_templates where event=$1 and enabled order by id`,
    [event],
  );
  return rules.rows.filter((rule) => matchRule(rule, values));
}
export async function adjustmentPreview(db: Sql, id: string, amount: number) {
  const user = await context(db, id);
  if (!user) throw new NotFoundException('收件账号不存在或已停用');
  const values = {
    ...user,
    amount,
    quantity: Math.abs(amount),
    balance: user.balance + amount,
  };
  const matched = await matchingRules(db, 'wallet.adjusted', values);
  return {
    balance: user.balance,
    notices: matched.map((rule) => ({
      id: rule.id,
      version: rule.version,
      ...renderRule(rule, values),
    })),
  };
}

// Call from the business transaction with a stable source ID. No trigger is exposed to ordinary clients.
export async function emitNotice(
  tx: PoolClient,
  emission: { event: string; source: string; recipient: string; data: Values },
) {
  const { source, recipient } = emission;
  const key = parse(eventKey, emission.event);
  if (!source || source.length > 250)
    throw new BadRequestException('缺少有效的事件编号');
  const spec = await findEvent(tx, key);
  const data = parse(variables, emission.data);
  checkValues(spec.fields, data);
  const sent = await tx.query(
    `insert into notice_runs(event,source,recipient) values($1,$2,$3) on conflict do nothing`,
    [key, source, recipient],
  );
  if (!sent.rowCount) return 0;
  const person = await context(tx, recipient);
  if (!person) return 0;
  const values: Values = { ...data, ...person };
  const matches = await matchingRules(tx, key, values);
  for (const rule of matches) {
    await dispatch(tx, {
      id: randomUUID(),
      actor: 'system',
      recipient,
      rule,
      ...renderRule(rule, values),
    });
  }
  return matches.length;
}
