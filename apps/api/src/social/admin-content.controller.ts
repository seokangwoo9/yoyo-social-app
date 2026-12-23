import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Headers,
  Param,
  Patch,
  Post,
  Res,
  UploadedFile,
  UseGuards,
  UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import type { Response } from 'express';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { DevAdminGuard } from '../feature-flags/dev-admin.guard';
import { one, parse, short } from '../common';
import { availability, itemFields } from './decoration-catalog';
import { assertVersion, checkAssets, record } from './content-write';
import { EventsService } from './events.service';
import { ContentStorage, maxUpload } from './decoration-storage';

const type = z.enum([
  'face',
  'cover',
  'gift',
  'sticker',
  'status',
  'reaction',
  'emoji',
  'entry',
  'brand',
]);
const input = z
  .object({
    kind: type,
    title: short(32),
    price: z.number().int().min(1).max(1000000).nullable().default(null),
    rank: z.number().int().min(0).max(999999).default(0),
    asset: z.uuid().nullable().default(null),
    status: availability.default('draft'),
    version: z.number().int().positive().optional(),
  })
  .strict();
type Item = z.infer<typeof input> & {
  id: number;
  code: string;
  released: boolean;
  version: number;
};
const images = new Set(['face', 'cover', 'gift', 'sticker', 'entry', 'brand']);
const fixed = new Set(['entry', 'brand']);

@Controller('admin/content')
@UseGuards(DevAdminGuard)
export class AdminContentController {
  constructor(
    private readonly db: DatabaseService,
    private readonly events: EventsService,
    private readonly storage: ContentStorage,
  ) {}
  @Get()
  async list() {
    const result = await this.db.query<Item>(
      `select ${itemFields},released,updated_at as "updatedAt" from content_items where kind<>'category' order by kind,rank,id`,
    );
    return { data: result.rows };
  }
  @Get('assets')
  async assets() {
    const result = await this.db.query(
      `select a.id,a.kind,a.mime,a.bytes,a.width,a.height,a.created_at as "createdAt",
        a.released_at as "releasedAt",
        (select count(*)::int from content_items i where i.asset=a.id) +
        (select count(*)::int from decoration_collections d where a.id in (d.carousel_asset,d.frame_asset,d.bubble_asset,d.banner_asset,d.wall_asset)
          or a.id::text in (d.style->'frame'->>'backgroundAsset', d.style->'frame'->>'foregroundAsset')) +
        (select count(*)::int from users u where u.avatar_asset=a.id::text) as "usageCount"
       from decoration_assets a order by a.created_at desc, a.id`,
    );
    return { data: result.rows };
  }
  @Get('assets/:id')
  preview(@Param('id') id: string, @Res({ passthrough: true }) res: Response) {
    return this.storage.serve(id, res, true);
  }
  @Post('assets')
  @UseInterceptors(
    FileInterceptor('file', {
      limits: { fileSize: maxUpload, files: 1, fields: 1 },
    }),
  )
  upload(
    @UploadedFile() file: Express.Multer.File,
    @Body('kind') kind: unknown,
  ) {
    return this.storage.upload(file, kind);
  }
  @Post('assets/:id/archive')
  async archiveAsset(
    @Param('id') rawId: string,
    @Body() rawBody: unknown,
    @Headers('x-admin-actor') actor = 'local-admin',
  ) {
    const id = parse(z.uuid(), rawId);
    const reason =
      parse(z.object({ reason: short(240).optional() }), rawBody ?? {})
        .reason ?? '';
    return this.db.transaction(async (tx) => {
      const asset = await one<{ id: string; usageCount: number }>(
        tx,
        `select a.id,
          (select count(*)::int from content_items i where i.asset=a.id) +
          (select count(*)::int from decoration_collections d where a.id in (d.carousel_asset,d.frame_asset,d.bubble_asset,d.banner_asset,d.wall_asset)
            or a.id::text in (d.style->'frame'->>'backgroundAsset', d.style->'frame'->>'foregroundAsset')) +
          (select count(*)::int from users u where u.avatar_asset=a.id::text) as "usageCount"
         from decoration_assets a where a.id=$1 for update`,
        [id],
        '素材不存在',
      );
      if (asset.usageCount > 0)
        throw new BadRequestException('素材仍在使用中，请先替换关联资源');
      const archived = await tx.query(
        'update decoration_assets set released_at=null where id=$1 returning id,released_at as "releasedAt"',
        [id],
      );
      await record(tx, actor, 'asset.archive', id, '素材下架', 'archived', {
        id,
        reason,
      });
      return archived.rows[0];
    });
  }
  @Post()
  create(
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor = 'local-admin',
  ) {
    return this.save(undefined, raw, actor);
  }
  @Patch(':kind/:id')
  update(
    @Param('kind') kind: string,
    @Param('id') id: string,
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor = 'local-admin',
  ) {
    return this.save(
      {
        kind: parse(type, kind),
        id: parse(z.coerce.number().int().min(0).max(2147483647), id),
      },
      raw,
      actor,
    );
  }
  private async save(
    key: { kind: string; id: number } | undefined,
    raw: unknown,
    actor: string,
  ) {
    const item = await this.db.transaction(async (tx) => {
      // Serialize changes so two admins cannot both remove the last default.
      await tx.query('select revision from content_revision for update');
      const prior = key
        ? await one<Item>(
            tx,
            `select ${itemFields},released from content_items where kind=$1 and id=$2 for update`,
            [key.kind, key.id],
          )
        : null;
      const patch = parse(z.record(z.string(), z.unknown()), raw);
      const base: Partial<Item> = { ...prior };
      delete base.id;
      delete base.code;
      delete base.released;
      const b = parse(input, { ...base, ...patch });
      const { kind, status, title } = b;
      const active = status === 'published';
      if (prior) assertVersion(prior.version, b.version);
      if (prior && prior.kind !== kind)
        throw new BadRequestException('请保持原分类');
      if (fixed.has(kind) && (!prior || !active))
        throw new BadRequestException('固定位置仅支持替换');
      if (prior?.released && status === 'draft')
        throw new BadRequestException('已发布的内容请使用下架');
      if (
        kind === 'status' &&
        (title.length > 16 ||
          title === '离线' ||
          (prior && prior.id < 2 && (title !== prior.title || !active)))
      )
        throw new BadRequestException('在线与隐身是系统状态，其他状态限 16 字');
      if (kind === 'emoji' || kind === 'reaction') {
        if (
          title.length > 12 ||
          [...new Intl.Segmenter().segment(title)].length !== 1 ||
          !/[\p{Extended_Pictographic}\p{Regional_Indicator}]/u.test(title)
        )
          throw new BadRequestException('请填写一个表情符号');
      }
      if (images.has(kind)) {
        if ((active || prior?.released) && !b.asset)
          throw new BadRequestException('请先上传图片');
        await checkAssets(tx, { [kind]: b.asset }, active || !!prior?.released);
      } else if (b.asset) throw new BadRequestException('该分类不需要图片');
      if (kind === 'gift' && !b.price)
        throw new BadRequestException('请设置礼物钻石');
      if (kind !== 'gift' && b.price)
        throw new BadRequestException('该分类不需要钻石');
      if (
        !active &&
        ['face', 'cover'].includes(kind) &&
        prior?.status === 'published'
      ) {
        const other = await tx.query(
          "select 1 from content_items where kind=$1 and id<>$2 and status='published' limit 1",
          [kind, prior.id],
        );
        if (!other.rowCount)
          throw new BadRequestException('请至少保留一个可用选项');
      }
      if (active && !images.has(kind)) {
        const duplicate = await tx.query(
          "select id from content_items where kind=$1 and id<>$2 and title=$3 and status='published'",
          [kind, key?.id ?? -1, title],
        );
        if (duplicate.rowCount)
          throw new BadRequestException('已经有同名的选项');
      }
      if (kind === 'status' && prior && title !== prior.title) {
        await tx.query('update users set status=$1 where status=$2', [
          title,
          prior.title,
        ]);
      }
      const id =
        prior?.id ??
        (
          await one<{ id: number }>(
            tx,
            "select nextval('content_ids')::int as id",
            [],
          )
        ).id;
      const code = prior?.code ?? kind + '/' + id;
      const result = await one<{ id: number; version: number }>(
        tx,
        `insert into content_items(kind,id,code,title,asset,rank,price,status,released)
        values($1,$2,$3,$4,$5,$6,$7,$8,$9)
        on conflict(kind,id) do update set title=excluded.title,asset=excluded.asset,rank=excluded.rank,price=excluded.price,
        status=excluded.status,released=excluded.released,version=content_items.version+1,updated_at=now() returning id,version`,
        [
          kind,
          id,
          code,
          title,
          b.asset,
          b.rank,
          b.price,
          status,
          active || !!prior?.released,
        ],
      );
      await record(
        tx,
        parse(short(80), actor),
        'content',
        code,
        title,
        status,
        patch,
      );
      return result;
    });
    this.events.contentChanged();
    return { ok: true, ...item };
  }
}
