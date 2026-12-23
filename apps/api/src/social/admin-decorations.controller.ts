import {
  BadRequestException,
  Body,
  Controller,
  Delete,
  Get,
  Headers,
  Param,
  Patch,
  Post,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { DevAdminGuard } from '../feature-flags/dev-admin.guard';
import { one, parse, short } from '../common';
import { availability, collectionFields, style } from './decoration-catalog';
import { assertVersion, checkAssets, record } from './content-write';
import { EventsService } from './events.service';

const ref = z.uuid().nullable().default(null);
const price = z.number().int().min(1, '钻石至少为 1').max(1000000);
const rank = z.number().int().min(0).max(999999).default(0);
const input = z
  .object({
    title: short(40),
    slogan: z.string().trim().max(80).default(''),
    tags: z.string().trim().max(240).default(''),
    status: availability.default('draft'),
    featured: z.boolean().default(false),
    featuredRank: rank,
    carouselRank: rank,
    carouselEnabled: z.boolean().default(true),
    carouselCta: short(14).default('立即试穿'),
    carouselAsset: ref,
    frameAsset: ref,
    // Optional keeps style.frame layers intact when a PATCH only changes
    // calibration. Passing null explicitly still clears a layer.
    frameBackgroundAsset: z.string().uuid().nullable().optional(),
    frameForegroundAsset: z.string().uuid().nullable().optional(),
    bubbleAsset: ref,
    bannerAsset: ref,
    wallAsset: ref,
    frameMonthlyPrice: price.default(12),
    framePermanentPrice: price.default(80),
    bubbleMonthlyPrice: price.default(10),
    bubblePermanentPrice: price.default(60),
    style: style.prefault({}),
    version: z.number().int().positive().optional(),
  })
  .strict();
type Input = z.infer<typeof input>;
type Stored = Input & {
  id: number;
  released: boolean;
  version: number;
  backgroundId: number;
};
const itemId = z.coerce.number().int().positive().max(2147483647);

@Controller('admin/decorations')
@UseGuards(DevAdminGuard)
export class AdminDecorationsController {
  constructor(
    private readonly db: DatabaseService,
    private readonly events: EventsService,
  ) {}
  @Get()
  async list() {
    const result = await this.db
      .query<Stored>(`select ${collectionFields},released,updated_at as "updatedAt"
      from decoration_collections order by status='published' desc,featured_rank,id`);
    return { data: result.rows };
  }
  @Post()
  create(
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor = 'local-admin',
  ) {
    return this.save(undefined, raw, actor);
  }
  @Patch(':id')
  update(
    @Param('id') id: string,
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor = 'local-admin',
  ) {
    return this.save(parse(itemId, id), raw, actor);
  }
  @Delete(':id')
  archive(
    @Param('id') id: string,
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor = 'local-admin',
  ) {
    const reason =
      parse(z.object({ reason: short(240).optional() }), raw ?? {}).reason ??
      '';
    return this.save(parse(itemId, id), { status: 'archived' }, actor, reason);
  }

  private async save(
    id: number | undefined,
    raw: unknown,
    actor: string,
    auditReason = '',
  ) {
    const saved = await this.db.transaction(async (tx) => {
      const prior =
        id === undefined
          ? null
          : await one<Stored>(
              tx,
              `select ${collectionFields},released from decoration_collections where id=$1 for update`,
              [id],
            );
      const patch = parse(z.record(z.string(), z.unknown()), raw);
      if (!Object.keys(patch).length)
        throw new BadRequestException('没有可更新的内容');
      const base: Partial<Stored> = { ...prior };
      Reflect.deleteProperty(base, 'bubbleScale');
      delete base.id;
      delete base.released;
      delete base.backgroundId;
      // PATCH may contain just one calibration axis. Keep the other axis,
      // layer references and bubble styling intact.
      if (prior && patch.style !== undefined) {
        const changes = parse(z.record(z.string(), z.unknown()), patch.style);
        const layerChanges = parse(
          z.record(z.string(), z.unknown()),
          changes.frame === undefined ? {} : changes.frame,
        );
        patch.style = {
          ...prior.style,
          ...changes,
          frame: { ...prior.style.frame, ...layerChanges },
        };
        delete base.frameBackgroundAsset;
        delete base.frameForegroundAsset;
      }
      const b = parse(input, { ...base, ...patch });
      const frame = {
        ...b.style.frame,
        backgroundAsset:
          b.frameBackgroundAsset !== undefined
            ? b.frameBackgroundAsset
            : (b.style.frame.backgroundAsset ?? null),
        foregroundAsset:
          b.frameForegroundAsset !== undefined
            ? b.frameForegroundAsset
            : (b.style.frame.foregroundAsset ?? null),
      };
      const persistedStyle = { ...b.style, frame };
      const hasFrame = !!(
        b.frameAsset ||
        frame.backgroundAsset ||
        frame.foregroundAsset
      );
      if (prior) assertVersion(prior.version, b.version);
      const publish = b.status === 'published';
      if (prior?.released) {
        if (b.status === 'draft')
          throw new BadRequestException('已发布的装扮请使用下架');
        const hadFrame =
          prior.frameAsset ||
          prior.frameBackgroundAsset ||
          prior.frameForegroundAsset;
        const removed = (
          ['bubbleAsset', 'wallAsset', 'bannerAsset'] as const
        ).some((key) => prior[key] && !b[key]);
        if ((hadFrame && !hasFrame) || removed)
          throw new BadRequestException(
            '已发布的装扮可替换图片或整体下架，请保留已有素材',
          );
      }
      if (publish) {
        if (!(hasFrame || b.bubbleAsset || b.bannerAsset || b.wallAsset))
          throw new BadRequestException('请至少上传一件装扮');
        if (
          b.carouselEnabled &&
          !b.carouselAsset &&
          !b.bannerAsset &&
          !b.wallAsset &&
          !(b.bubbleAsset && hasFrame)
        )
          b.carouselEnabled = false;
        if (b.carouselEnabled && b.title.length > 16 && !b.carouselAsset)
          throw new BadRequestException('模板轮播建议使用 16 字以内的名称');
      }
      await checkAssets(
        tx,
        {
          frame: b.frameAsset,
          frameBackground: frame.backgroundAsset,
          frameForeground: frame.foregroundAsset,
          bubble: b.bubbleAsset,
          banner: b.bannerAsset,
          wall: b.wallAsset,
          carousel: b.carouselAsset,
        },
        publish || !!prior?.released,
      );
      const values = [
        b.title,
        b.slogan,
        b.tags,
        b.status,
        b.featured,
        b.featuredRank,
        b.carouselRank,
        b.carouselEnabled,
        b.carouselCta,
        b.carouselAsset,
        b.frameAsset,
        b.bubbleAsset,
        b.bannerAsset,
        b.wallAsset,
        b.frameMonthlyPrice,
        b.framePermanentPrice,
        b.bubbleMonthlyPrice,
        b.bubblePermanentPrice,
        persistedStyle,
        publish || !!prior?.released,
      ];
      const columns = [
        'title',
        'slogan',
        'tags',
        'status',
        'featured',
        'featured_rank',
        'carousel_rank',
        'carousel_enabled',
        'carousel_cta',
        'carousel_asset',
        'frame_asset',
        'bubble_asset',
        'banner_asset',
        'wall_asset',
        'frame_monthly_price',
        'frame_permanent_price',
        'bubble_monthly_price',
        'bubble_permanent_price',
        'style',
        'released',
      ];
      const result = await tx.query<{ id: number; version: number }>(
        prior
          ? `update decoration_collections set ${columns.map((col, i) => col + '=$' + (i + 1)).join(',')},updated_at=now(),version=version+1
          where id=$${values.length + 1} returning id,version`
          : `insert into decoration_collections(${columns.join(',')}) values(${columns.map((_, i) => '$' + (i + 1)).join(',')}) returning id,version`,
        prior ? [...values, prior.id] : values,
      );
      const item = result.rows[0];
      await record(
        tx,
        parse(short(80), actor),
        'decoration',
        String(item.id),
        b.title,
        b.status,
        { ...patch, ...(auditReason ? { reason: auditReason } : {}) },
      );
      return item;
    });
    this.events.contentChanged('decorations');
    return { ok: true, ...saved };
  }
}
