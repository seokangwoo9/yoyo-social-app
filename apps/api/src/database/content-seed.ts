import { ContentFiles } from './content-files';
import { randomUUID } from 'node:crypto';
import type { PoolClient } from 'pg';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import sharp from 'sharp';
import { style } from '../social/decoration-catalog';

const seedRoot = resolve(process.env.CONTENT_SEED_ROOT ?? 'content-seed');
type Seed = {
  packs: {
    id: number;
    title: string;
    slogan: string;
    tags: string;
    fm: number;
    fp: number;
    bm: number;
    bp: number;
    style: object;
  }[];
  items: {
    kind: string;
    id: number;
    title: string;
    asset?: string;
    price?: number;
  }[];
};

// Only executed in the migration transaction. Client and admin use the same rows from here on.
export async function seedContent(tx: PoolClient) {
  const manifest = JSON.parse(
    await readFile(resolve(seedRoot, 'catalog.json'), 'utf8'),
  ) as Seed;
  const known = new Map<string, string>();
  async function asset(kind: string, key: string) {
    if (known.has(key)) return known.get(key)!;
    const file = await readFile(resolve(seedRoot, key));
    const { width, height } = await sharp(file).metadata();
    const result = await tx.query<{ id: string }>(
      `
      insert into decoration_assets(kind,storage_key,mime,bytes,width,height,released_at)
      values($1,$2,'image/webp',$3,$4,$5,now())
      on conflict(storage_key) do update set bytes=excluded.bytes returning id`,
      [kind, 'seed/' + key, file.length, width, height],
    );
    known.set(key, result.rows[0].id);
    return result.rows[0].id;
  }
  for (const pack of manifest.packs) {
    const files: string[] = [];
    for (const k of ['frame', 'bubble', 'banner', 'wall'])
      files.push(await asset(k, 'dress/' + k + pack.id + '.webp'));
    await tx.query(
      `
      insert into decoration_collections(id,title,slogan,tags,frame_monthly_price,frame_permanent_price,
        bubble_monthly_price,bubble_permanent_price,style,status,released,featured,featured_rank,carousel_rank,
        background_id,frame_asset,bubble_asset,banner_asset,wall_asset)
      values ($1,$2,$3,$4,$5,$6,$7,$8,$9,'published',true,true,$1,$1,8+$1,$10,$11,$12,$13)
      on conflict(id) do update set title=excluded.title,slogan=excluded.slogan,tags=excluded.tags,
        frame_monthly_price=excluded.frame_monthly_price,frame_permanent_price=excluded.frame_permanent_price,
        bubble_monthly_price=excluded.bubble_monthly_price,bubble_permanent_price=excluded.bubble_permanent_price,
        style=excluded.style,released=true,background_id=excluded.background_id,carousel_rank=excluded.carousel_rank,
        frame_asset=excluded.frame_asset,bubble_asset=excluded.bubble_asset,carousel_asset=null,
        banner_asset=excluded.banner_asset,wall_asset=excluded.wall_asset
      where decoration_collections.updated_at=decoration_collections.created_at
        and exists(select 1 from decoration_assets a where a.id=decoration_collections.frame_asset and a.storage_key like 'legacy/%')`,
      [
        pack.id,
        pack.title,
        pack.slogan,
        pack.tags,
        pack.fm,
        pack.fp,
        pack.bm,
        pack.bp,
        style.parse(pack.style),
        ...files,
      ],
    );
  }
  for (const row of manifest.items) {
    const key =
      row.kind === 'sticker'
        ? 'sticker/' + row.id
        : (row.asset ?? row.kind + '/' + row.id);
    await tx.query(
      `insert into content_items(kind,id,title,code,asset,price,rank,status,released)
      values($1,$2,$3,$4,$5,$6,$2,'published',true) on conflict do nothing`,
      [
        row.kind,
        row.id,
        row.title,
        key,
        row.asset ? await asset(row.kind, row.asset) : null,
        row.price,
      ],
    );
  }
  await tx.query(`delete from decoration_assets a where bytes=1 and storage_key like 'legacy/%'
    and not exists(select 1 from decoration_collections c where a.id in (c.carousel_asset,c.frame_asset,c.bubble_asset,c.banner_asset,c.wall_asset)
      or a.id::text in (c.style->'frame'->>'backgroundAsset', c.style->'frame'->>'foregroundAsset'))`);
}

export async function importSeedFiles(tx: PoolClient) {
  const rows = await tx.query<{
    id: string;
    storage_key: string;
    mime: string;
    bytes: number;
  }>(
    "select id,storage_key,mime,bytes from decoration_assets where storage_key like 'seed/%' for update",
  );
  if (!rows.rowCount) return;
  const files = new ContentFiles();
  for (const file of rows.rows) {
    const path = file.storage_key.slice(5);
    if (!/^(art|dress)\/[a-z0-9]+\.webp$/i.test(path))
      throw new Error('Unknown initial asset');
    const bytes = await readFile(resolve(seedRoot, path));
    if (bytes.length !== file.bytes)
      throw new Error('Initial asset size mismatch: ' + path);
    const key = await files.put(randomUUID(), bytes, file.mime);
    await tx.query('update decoration_assets set storage_key=$1 where id=$2', [
      key,
      file.id,
    ]);
  }
}
