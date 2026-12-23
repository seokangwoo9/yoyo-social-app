import { BadRequestException, ConflictException } from '@nestjs/common';
import type { Sql } from '../common';

export function assertVersion(actual: number, supplied?: number) {
  if (supplied !== undefined && actual !== supplied)
    throw new ConflictException('内容已被其他人修改，请刷新后再编辑');
}
export async function record(
  db: Sql,
  actor: string,
  action: string,
  target: string,
  title: string,
  state: string,
  changes: object,
) {
  await db.query(
    'insert into admin_changes(action,target,actor,payload) values($1,$2,$3,$4)',
    [action, target, actor, { reason: title, state, changes }],
  );
  await db.query('update content_revision set revision=revision+1');
}
export async function checkAssets(
  db: Sql,
  images: Record<string, string | null | undefined>,
  publish: boolean,
) {
  const ids = Object.values(images).filter(Boolean);
  if (!ids.length) return;
  const found = await db.query<{ id: string; kind: string }>(
    'select id,kind from decoration_assets where id=any($1::uuid[]) for share',
    [ids],
  );
  for (const [kind, id] of Object.entries(images)) {
    if (!id) continue;
    const actual = found.rows.find((a) => a.id === id)?.kind;
    const expected = kind.startsWith('frame') ? 'frame' : kind;
    if (actual !== expected && !(expected === 'sticker' && actual === 'gift'))
      throw new BadRequestException('素材不存在或类型不匹配，请重新上传');
  }
  if (publish)
    await db.query(
      'update decoration_assets set released_at=now() where id=any($1::uuid[]) and released_at is null',
      [ids],
    );
}
