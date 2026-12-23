import {
  BadRequestException,
  Injectable,
  NotFoundException,
  StreamableFile,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import type { Response } from 'express';
import sharp from 'sharp';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { ContentFiles } from '../database/content-files';
import { one, parse } from '../common';

const assetKinds = z.enum([
  'frame',
  'bubble',
  'banner',
  'wall',
  'carousel',
  'face',
  'cover',
  'sticker',
  'gift',
  'entry',
  'brand',
  'notice',
]);
const mimeTypes = {
  webp: 'image/webp',
  png: 'image/png',
  jpeg: 'image/jpeg',
  gif: 'image/gif',
};
type Asset = { storageKey: string; mime: string; bytes: number };
export const maxUpload = 12 * 1024 * 1024;

export async function inspect(kind: string, buffer: Buffer) {
  const input = sharp(buffer, {
    limitInputPixels: 16_777_216,
    animated: true,
    failOn: 'error',
  });
  const meta = await input.metadata().catch(() => null);
  if (
    !meta ||
    !Object.hasOwn(mimeTypes, meta.format) ||
    !meta.width ||
    !meta.height
  )
    throw new BadRequestException('请选择有效的 PNG、WebP、GIF 或 JPG 图片');
  const width = meta.width,
    height = meta.pageHeight ?? meta.height;
  if (
    width > 4096 ||
    height > 4096 ||
    meta.height * width > 16_777_216 ||
    (meta.pages ?? 1) > 160
  )
    throw new BadRequestException('图片尺寸或动画帧数过大，请先压缩');
  if (kind === 'frame' && (width !== height || !meta.hasAlpha))
    throw new BadRequestException('头像框需为带透明通道的正方形图片');
  if (kind === 'bubble' && (width * 3 !== height * 5 || width < 240))
    throw new BadRequestException('气泡宽高比需为 5:3，建议 600 × 360 像素');
  const stats = await input.stats().catch(() => null);
  if (!stats || (kind === 'frame' && stats.isOpaque))
    throw new BadRequestException('请检查图片完整性和透明区域');
  return {
    width,
    height,
    mime: mimeTypes[meta.format as keyof typeof mimeTypes],
    animationType:
      kind === 'frame' && ((meta.pages ?? 1) > 1 || meta.format === 'gif')
        ? 'animated'
        : 'static',
  };
}

async function framePreview(buffer: Buffer) {
  const avatar = Buffer.from(
    `<svg width="256" height="256" viewBox="0 0 256 256" xmlns="http://www.w3.org/2000/svg">
      <defs><linearGradient id="a" x1="0" y1="0" x2="1" y2="1">
        <stop stop-color="#7dd3fc"/><stop offset=".5" stop-color="#818cf8"/><stop offset="1" stop-color="#f9a8d4"/>
      </linearGradient></defs><circle cx="128" cy="128" r="80" fill="url(#a)"/>
      <circle cx="128" cy="108" r="30" fill="#fff" fill-opacity=".86"/>
      <path d="M68 195c10-35 110-35 120 0" fill="#fff" fill-opacity=".86"/>
    </svg>`,
  );
  const frame = await sharp(buffer, { page: 0, failOn: 'error' })
    .resize(256, 256, { fit: 'fill' })
    .png()
    .toBuffer();
  return sharp(avatar)
    .composite([{ input: frame }])
    .png()
    .toBuffer();
}

@Injectable()
export class ContentStorage {
  private readonly files = new ContentFiles();
  constructor(private readonly db: DatabaseService) {}
  async upload(file: Express.Multer.File, rawKind: unknown) {
    const kind = parse(assetKinds, rawKind);
    if (!file?.size) throw new BadRequestException('请选择非空素材');
    const { width, height, mime, animationType } = await inspect(
      kind,
      file.buffer,
    );
    const id = randomUUID();
    const key = await this.files.put(id, file.buffer, mime);
    let previewId: string | undefined;
    let previewKey: string | undefined;
    try {
      await this.db.query(
        'insert into decoration_assets(id,kind,storage_key,mime,bytes,width,height) values($1,$2,$3,$4,$5,$6,$7)',
        [id, kind, key, mime, file.size, width, height],
      );
      if (kind === 'frame') {
        previewId = randomUUID();
        const preview = await framePreview(file.buffer);
        previewKey = await this.files.put(previewId, preview, mimeTypes.png);
        await this.db.query(
          `insert into decoration_assets(id,kind,storage_key,mime,bytes,width,height,released_at)
           values($1,'preview',$2,'image/png',$3,256,256,now())`,
          [previewId, previewKey, preview.length],
        );
      }
      return {
        id,
        kind,
        mime,
        bytes: file.size,
        width,
        height,
        animationType,
        previewId: previewId ?? null,
      };
    } catch (error) {
      await this.db
        .query('delete from decoration_assets where id=any($1::uuid[])', [
          [id, previewId].filter(Boolean),
        ])
        .catch(() => undefined);
      if (previewKey)
        await this.files.discard(previewKey).catch(() => undefined);
      await this.files.discard(key).catch(() => undefined);
      throw error;
    }
  }
  async serve(raw: string, res: Response, admin = false) {
    const id = parse(z.uuid(), raw);
    const file = await one<Asset>(
      this.db,
      `select storage_key as "storageKey",mime,bytes from decoration_assets
      where id=$1 and ($2 or released_at is not null)`,
      [id, admin],
      '素材不存在',
    );
    try {
      const stream = await this.files.get(file.storageKey);
      res.set({
        'Cache-Control': admin
          ? 'private, no-store'
          : 'public, max-age=31536000, immutable',
        'X-Content-Type-Options': 'nosniff',
      });
      return new StreamableFile(stream, {
        type: file.mime,
        length: file.bytes,
      });
    } catch {
      throw new NotFoundException('素材文件不存在');
    }
  }
}
