import { BadRequestException } from '@nestjs/common';
import { z } from 'zod';
import type { Sql } from '../common';

export const slots = ['bubble', 'frame'] as const;
export const availability = z.enum(['draft', 'published', 'archived']);
const color = z.string().regex(/^#[0-9a-fA-F]{6}$/, '颜色请使用六位十六进制值');
const pixels = z.number().int().min(0).max(40);
export const assetRef = z.string().uuid().nullable().default(null);
export const avatarFrame = z
  .object({
    renderVersion: z.literal(2).default(2),
    frameId: z.string().trim().max(120).default(''),
    backgroundAsset: assetRef,
    foregroundAsset: assetRef,
    canvasWidth: z.literal(512).default(512),
    canvasHeight: z.literal(512).default(512),
    frameScale: z.number().min(0.5).max(2.5).default(1),
    frameOffsetX: z.number().min(-1024).max(1024).default(0),
    frameOffsetY: z.number().min(-1024).max(1024).default(0),
    avatarShape: z.enum(['circle', 'rounded', 'square']).default('circle'),
    animationType: z.enum(['static', 'animated']).default('static'),
  })
  .strict();
export const style = z
  .object({
    frame: avatarFrame.prefault({}),
    ink: color.default('#16456c'),
    accent: color.default('#1968ae'),
    tint: color.default('#ebf7ff'),
    cut: z
      .tuple([
        z.number().int().min(0).max(50),
        z.number().int().min(0).max(36),
        z.number().int().min(80).max(120),
        z.number().int().min(37).max(72),
      ])
      .default([36, 30, 84, 44]),
    inset: z.tuple([pixels, pixels, pixels, pixels]).default([18, 22, 22, 12]),
  })
  .strict();
export const collectionFields = `id,title,slogan,tags,status,featured,featured_rank as "featuredRank",
 carousel_enabled as "carouselEnabled",carousel_cta as "carouselCta",carousel_rank as "carouselRank",
 carousel_asset as "carouselAsset",frame_asset as "frameAsset",
 (style->'frame'->>'backgroundAsset') as "frameBackgroundAsset",
 (style->'frame'->>'foregroundAsset') as "frameForegroundAsset",
 bubble_asset as "bubbleAsset",(select width::float8/120 from decoration_assets where id=bubble_asset) as "bubbleScale",
 banner_asset as "bannerAsset",wall_asset as "wallAsset",style,version,background_id as "backgroundId",
 frame_monthly_price as "frameMonthlyPrice",frame_permanent_price as "framePermanentPrice",
 bubble_monthly_price as "bubbleMonthlyPrice",bubble_permanent_price as "bubblePermanentPrice"`;
export type Collection = {
  id: number;
  title: string;
  status: string;
  frameAsset: string | null;
  frameBackgroundAsset: string | null;
  frameForegroundAsset: string | null;
  bubbleAsset: string | null;
  frameMonthlyPrice: number;
  framePermanentPrice: number;
  bubbleMonthlyPrice: number;
  bubblePermanentPrice: number;
};
export function products(c: Collection) {
  return slots
    .filter((k) =>
      k === 'frame'
        ? c.frameAsset || c.frameBackgroundAsset || c.frameForegroundAsset
        : c[`${k}Asset`],
    )
    .map((k) => ({
      id: c.id,
      kind: k,
      name: c.title + (k === 'frame' ? '头像框' : '气泡'),
      monthlyPrice: c[`${k}MonthlyPrice`],
      permanentPrice: c[`${k}PermanentPrice`],
    }));
}
export async function forSale(db: Sql, id: number, kind: string) {
  const found = (
    await db.query<Collection>(
      `select ${collectionFields} from decoration_collections where id=$1 and status='published' for share`,
      [id],
    )
  ).rows[0];
  const selected = found
    ? products(found).filter((p) => kind === 'set' || p.kind === kind)
    : [];
  if (selected.length !== (kind === 'set' ? 2 : 1))
    throw new BadRequestException('装扮已下架或不存在，请刷新商城');
  return selected;
}
export const itemFields = 'id,kind,code,title,asset,price,rank,status,version';
export async function requireOption(
  db: Sql,
  kind: string,
  value: string,
  current?: string,
) {
  const result = await db.query(
    `select id from content_items where kind=$1 and status='published'
     and (case when kind in ('face','cover') then code else title end)=$2`,
    [kind, value],
  );
  if (!result.rowCount && current !== value)
    throw new BadRequestException('选项已变更，请刷新后重新选择');
}
export async function firstOption(db: Sql, kind: string) {
  const result = await db.query<{ value: string }>(
    `select case when kind in ('face','cover') then code else title end as value
    from content_items where kind=$1 and status='published' order by rank,id limit 1`,
    [kind],
  );
  if (!result.rowCount) throw new BadRequestException('暂无可用选项');
  return result.rows[0].value;
}
