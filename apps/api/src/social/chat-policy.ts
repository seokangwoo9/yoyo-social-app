import { ForbiddenException } from '@nestjs/common';
import { assertAllowed, one, type Sql } from '../common';
import type { FeatureFlagsService } from '../feature-flags/feature-flags.service';

export type Membership = {
  id: string;
  kind: 'direct' | 'group' | 'self';
  title: string;
  role: 'owner' | 'admin' | 'member';
  noTalk: boolean;
  silenced: boolean;
  cleared: string;
  peer?: string;
  welcome: string;
  announcement: string;
  access: string;
};

export async function membership(
  db: Sql,
  id: string,
  chat: string,
  lock = false,
) {
  return one<Membership>(
    db,
    `select t.id,t.title,t.kind,p.role,p.silenced as "noTalk",p.cleared,t.silenced,t.welcome,t.announcement,t.access,
 (select member from participants where chat=t.id and member<>$1 order by member limit 1) as peer
 from threads t join participants p on p.chat=t.id where t.id=$2 and p.member=$1 and t.closed_at is null
 ${lock ? 'for update of t,p' : ''}`,
    [id, chat],
    '会话不存在或你已退出',
  );
}

export async function maySend(
  db: Sql,
  flags: FeatureFlagsService,
  id: string,
  chat: string,
) {
  const member = await membership(db, id, chat, true);
  if (member.kind === 'group') {
    flags.require('social.groups.send', id);
    if (member.noTalk || (member.role === 'member' && member.silenced))
      throw new ForbiddenException('你已被禁言');
  } else {
    flags.require('social.chat.direct', id);
    if (member.kind === 'direct') {
      if (!member.peer) throw new ForbiddenException('会话不可用');
      await assertAllowed(db, id, member.peer);
      const privacy = await one<{ official: boolean; restricted: boolean }>(
        db,
        `select official, settings->>'direct'='friends'
 and not exists(select 1 from connections c where c.owner=$2 and c.peer=$1 and c.friend) as restricted from users u where id=$2`,
        [id, member.peer],
      );
      if (privacy.official) throw new ForbiddenException('官方账号不接收回复');
      if (privacy.restricted)
        throw new ForbiddenException('请先添加对方为好友');
    }
  }
  return member;
}

export async function ensureThread(db: Sql, id: string, peer: string) {
  await assertAllowed(db, id, peer);
  const { id: chat } = await one(db, 'select chat_key($1,$2) as id', [
    id,
    peer,
  ]);
  await db.query(
    'insert into threads(id,kind) values($1,$2) on conflict do nothing',
    [chat, id === peer ? 'self' : 'direct'],
  );
  await db.query(
    'insert into participants(chat,member) values($1,$2),($1,$3) on conflict do nothing',
    [chat, id, peer],
  );
  return chat;
}

export function requireManager(m: Membership, owner = false) {
  if (
    m.kind !== 'group' ||
    m.role === 'member' ||
    (owner && m.role !== 'owner')
  )
    throw new ForbiddenException('需要相应的管理权限');
}
