import {
  Body,
  Headers,
  Controller,
  Get,
  Post,
  Patch,
  UseGuards,
  Param,
  Res,
  UseInterceptors,
  UploadedFile,
  BadRequestException,
  Query,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import type { Response } from 'express';
import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { DevAdminGuard } from '../feature-flags/dev-admin.guard';
import { one, parse, short, userKey } from '../common';
import { EventsService } from './events.service';
import { dispatch } from './notice-engine';
import { ContentStorage, maxUpload } from './decoration-storage';
import { NoticeImages } from './notice-images';

const publish = z
  .object({
    title: short(80).default('YOYO 官方通知'),
    text: z.string().trim().max(5000).default(''),
    clientId: z.uuid().optional(),
    image: z.uuid().nullable().default(null),
    audience: z.enum(['all', 'user']).optional(),
    recipient: userKey.optional(),
    officialId: userKey.optional(),
  })
  .strict()
  .refine((b) => b.text || b.image, '请填写正文或选择照片')
  .refine(
    (b) => (b.audience === 'user' ? !!b.recipient : !b.recipient),
    '请核对发送对象',
  );

@Controller('admin/official')
@UseGuards(DevAdminGuard)
export class OfficialController {
  constructor(
    private readonly db: DatabaseService,
    private readonly events: EventsService,
    private readonly images: NoticeImages,
    private readonly storage: ContentStorage,
  ) {}

  @Get('accounts')
  async accounts() {
    const rows = await this.db.query(
      `select u.id,u.number::text,u.display_name as name,u.avatar_asset as "avatarAsset",u.bio,
       u.status,u.official_type as "type",u.official_config as config,u.created_at as "createdAt",
       u.suspended_at as "suspendedAt",
       (select count(*)::int from threads t where t.service and exists(select 1 from participants p where p.chat=t.id and p.member=u.id)) as "channelCount"
       from users u where u.official order by u.suspended_at is null desc,u.created_at asc,u.id`,
    );
    return { data: rows.rows };
  }

  @Post('accounts/:id/avatar')
  @UseInterceptors(
    FileInterceptor('file', {
      limits: { fileSize: maxUpload, files: 1, fields: 0 },
    }),
  )
  async uploadAvatar(
    @Param('id') id: string,
    @UploadedFile() file: Express.Multer.File,
    @Headers('x-admin-actor') actor: string,
  ) {
    const asset = await this.storage.upload(file, 'face');
    const saved = await this.db.transaction(async (tx) => {
      const current = await one<{ name: string }>(
        tx,
        'select display_name as name from users where id=$1 and official for update',
        [id],
        '官方服务号不存在',
      );
      const next = await one<{ id: number; code: string }>(
        tx,
        "select id,'face/'||id::text as code from (select nextval('content_ids')::int as id) next_asset",
        [],
      );
      await tx.query(
        `insert into content_items(kind,id,code,title,asset,rank,price,status,released)
         values('face',$1,$2,$3,$4,0,null,'published',true)`,
        [next.id, next.code, current.name + '头像', asset.id],
      );
      await tx.query(
        'update users set avatar_asset=$2 where id=$1 and official',
        [id, next.code],
      );
      await tx.query(
        `update threads set avatar=$2 where service and exists(select 1 from participants p where p.chat=threads.id and p.member=$1)`,
        [id, next.code],
      );
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('official',$1,$2,$3)",
        [id, actor, { action: 'avatar', asset: asset.id }],
      );
      return { avatarAsset: next.code, assetId: asset.id };
    });
    this.events.contentChanged();
    return { ok: true, ...saved };
  }

  @Post('accounts')
  async createAccount(
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor: string,
  ) {
    const b = parse(
      z
        .object({
          id: z
            .string()
            .trim()
            .min(3)
            .max(48)
            .regex(/^[a-z0-9][a-z0-9_-]*$/),
          name: short(32),
          avatarAsset: z.string().trim().min(1).max(160),
          bio: z.string().trim().max(240).default(''),
          category: z.string().trim().max(32).default('官方服务号'),
        })
        .strict(),
      raw,
    );
    const result = await this.db.transaction(async (tx) => {
      const row = await tx.query<{ id: string }>(
        `insert into users(id,display_name,avatar_asset,bio,official,official_type,official_config,password_hash,status)
         values($1,$2,$3,$4,true,'service',$5::jsonb,null,'在线') returning id`,
        [
          b.id,
          b.name,
          b.avatarAsset,
          b.bio,
          JSON.stringify({ category: b.category }),
        ],
      );
      if (!row.rowCount) throw new BadRequestException('无法创建官方服务号');
      await tx.query(
        'insert into wallets(user_id,coins) values($1,0) on conflict(user_id) do nothing',
        [b.id],
      );
      await tx.query(
        `insert into threads(id,kind,title,avatar,service)
        select chat_key($1,u.id),'direct',$2,$3,true from users u where not u.official and u.suspended_at is null
        on conflict(id) do nothing`,
        [b.id, b.name, b.avatarAsset],
      );
      await tx.query(
        `insert into participants(chat,member)
        select chat_key($1,u.id),m from users u cross join lateral (values ($1),(u.id)) x(m)
        where not u.official and u.suspended_at is null on conflict(chat,member) do nothing`,
        [b.id],
      );
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('official',$1,$2,$3)",
        [b.id, actor, { action: 'create', name: b.name }],
      );
      return { id: b.id };
    });
    this.events.contentChanged();
    return { ok: true, ...result };
  }

  @Patch('accounts/:id')
  async updateAccount(
    @Param('id') id: string,
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor: string,
  ) {
    const b = parse(
      z
        .object({
          name: short(32).optional(),
          avatarAsset: z.string().trim().min(1).max(160).optional(),
          bio: z.string().trim().max(240).optional(),
          category: z.string().trim().max(32).optional(),
          enabled: z.boolean().optional(),
        })
        .strict(),
      raw,
    );
    const result = await this.db.transaction(async (tx) => {
      const current = await one<{
        id: string;
        config: Record<string, unknown>;
      }>(
        tx,
        'select id,official_config as config from users where id=$1 and official for update',
        [id],
        '官方服务号不存在',
      );
      const config =
        b.category === undefined
          ? current.config
          : { ...current.config, category: b.category };
      const updated = await tx.query(
        `update users set display_name=coalesce($2,display_name),avatar_asset=coalesce($3,avatar_asset),
        bio=coalesce($4,bio),official_config=$5::jsonb,suspended_at=case when $6::boolean is null then suspended_at when $6 then null else now() end,
        status=case when $6=false then '停用' else status end where id=$1 and official`,
        [
          id,
          b.name ?? null,
          b.avatarAsset ?? null,
          b.bio ?? null,
          JSON.stringify(config),
          b.enabled ?? null,
        ],
      );
      if (!updated.rowCount)
        throw new BadRequestException('官方服务号未发生变化');
      await tx.query(
        `update threads set title=coalesce($2,title),avatar=coalesce($3,avatar),service=true
        where service and exists(select 1 from participants p where p.chat=threads.id and p.member=$1)`,
        [id, b.name ?? null, b.avatarAsset ?? null],
      );
      await tx.query(
        "insert into admin_changes(action,target,actor,payload) values('official',$1,$2,$3)",
        [id, actor, { action: 'update', ...b }],
      );
      return { ok: true };
    });
    this.events.contentChanged();
    return result;
  }

  @Get('images/:id')
  preview(@Param('id') id: string, @Res({ passthrough: true }) res: Response) {
    return this.images.read(id, res, null);
  }
  @Post('images')
  @UseInterceptors(
    FileInterceptor('file', {
      limits: { fileSize: maxUpload, files: 1, fields: 0 },
    }),
  )
  upload(
    @UploadedFile() file: Express.Multer.File,
    @Headers('x-admin-actor') actor: string,
  ) {
    return this.images.add(file, actor);
  }

  @Get('recipient/:key')
  recipient(@Param('key') key: string) {
    return one<{ id: string; name: string; number: string }>(
      this.db,
      'select id,display_name as name,number::text from users where (id=$1 or number::text=$1) and not official and suspended_at is null',
      [parse(userKey, key)],
      '未找到可接收通知的账号',
    );
  }

  @Get('messages')
  async messages(
    @Query('user') user?: string,
    @Query('official') official?: string,
  ) {
    const recipient = user === undefined ? null : parse(userKey, user);
    const sender = official === undefined ? null : parse(userKey, official);
    const result = await this.db.query(
      `select b.id::text,b.body,jsonb_build_object('title',b.title,'image',b.image,'event',b.event,'template',b.template_name,
     'officialId',b.official_id,
     'recipient',case when b.recipient is not null then jsonb_build_object('id',u.id,'name',u.display_name,'number',u.number::text) end) as extra,
      b.created_at as time,b.recipients from notice_batches b left join users u on u.id=b.recipient
      where ($1::text is null or b.recipient=$1)
        and ($2::text is null or b.official_id=$2 or ($2='official-yoyo' and b.official_id is null))
     union all
     select min(m.id),min(m.body),min(m.extra::text)::jsonb,min(m.sent_at),count(*)::int from messages m
     where $1::text is null and m.extra->>'official'='true'
       and ($2::text is null or m.extra->>'officialId'=$2)
       and not exists(select 1 from notice_batches b where b.id::text=m.extra->>'broadcastId')
     group by coalesce(m.extra->>'broadcastId',m.id),m.body,m.extra order by time desc limit 200`,
      [recipient, sender],
    );
    return { data: result.rows };
  }

  @Post('publish')
  async publish(@Body() raw: unknown, @Headers('x-admin-actor') actor: string) {
    const b = parse(publish, raw);
    // Keep existing text-only publishers compatible. The editor always sends an explicit scope.
    if (!b.audience && (b.image || b.clientId))
      throw new BadRequestException('请选择发送范围');
    const id = b.clientId ?? randomUUID();
    const recipient = b.recipient ?? null;
    const result = await this.db.transaction(async (tx) => {
      if (recipient)
        await one(
          tx,
          'select id from users where id=$1 and not official and suspended_at is null for share',
          [recipient],
          '该账号无法接收通知',
        );
      const official = await one<{ id: string }>(
        tx,
        `select id from users where id=coalesce($1,'official-yoyo') and official and suspended_at is null`,
        [b.officialId ?? null],
        '官方服务号不存在或已停用',
      );
      const delivery = await dispatch(tx, {
        id,
        actor,
        recipient,
        title: b.title,
        body: b.text,
        image: b.image,
        officialId: official.id,
      });
      if (!delivery.duplicate)
        await tx.query(
          "insert into admin_changes(action,target,actor,payload) values('notice',$1,$2,$3)",
          [
            recipient ?? id,
            actor,
            {
              reason: b.title,
              recipients: delivery.ids.length,
              batch: id,
              scope: recipient ? 'user' : 'all',
            },
          ],
        );
      return delivery;
    });
    if (result.ids.length) this.events.send(result.ids, 'sync', 'official');
    return {
      ok: true,
      id,
      recipients: result.ids.length,
      duplicate: result.duplicate,
    };
  }
}
