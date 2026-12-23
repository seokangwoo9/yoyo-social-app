import {
  BadRequestException,
  Controller,
  Get,
  Headers,
  NotFoundException,
  OnModuleDestroy,
  OnModuleInit,
  Param,
  Post,
  Res,
  StreamableFile,
  UploadedFile,
  UseGuards,
  UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import type { Response } from 'express';
import { randomUUID } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { mkdir, unlink, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { objectStore } from '../database/content-files';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { Actor, AuthGuard } from '../auth/auth.guard';
import { FeatureFlagsService } from '../feature-flags/feature-flags.service';
import { one, parse } from '../common';

const sizeLimit = 20 * 1024 * 1024;
type Upload = {
  id: string;
  mime: string;
  bytes: number;
  name: string;
  kind: string;
};
function detect(kind: string, bytes: Buffer) {
  const prefix = bytes.subarray(0, 20);
  if (kind === 'file') return 'application/octet-stream';
  if (kind === 'image') {
    if (prefix.subarray(0, 3).equals(Buffer.from([255, 216, 255])))
      return 'image/jpeg';
    if (prefix.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex')))
      return 'image/png';
    if (prefix.toString('ascii', 0, 4) === 'GIF8') return 'image/gif';
    if (prefix.toString('ascii', 8, 12) === 'WEBP') return 'image/webp';
  }
  if (kind === 'audio') {
    if (prefix.toString('ascii', 4, 8) === 'ftyp') return 'audio/mp4';
    if (prefix.toString('ascii', 8, 12) === 'WAVE') return 'audio/wav';
    if (prefix[0] === 255 || prefix.toString('ascii', 0, 3) === 'ID3')
      return 'audio/mpeg';
  }
  if (kind === 'video' && prefix.toString('ascii', 4, 8) === 'ftyp')
    return 'video/mp4';
  throw new BadRequestException('不支持这个媒体格式，可改用文件发送');
}

@Controller('media')
@UseGuards(AuthGuard)
export class MediaController implements OnModuleInit, OnModuleDestroy {
  private readonly root = resolve(
    process.env.MEDIA_ROOT ?? '.media',
    process.env.YOYO_TEST_SCHEMA ?? '',
  );
  private readonly store = objectStore();
  private readonly bucket = process.env.MINIO_BUCKET ?? 'yoyo-private';
  private cleanupTimer?: NodeJS.Timeout;
  private readonly retentionDays = Math.max(
    1,
    Number.parseInt(process.env.YOYO_MESSAGE_RETENTION_DAYS ?? '90', 10) || 90,
  );
  constructor(
    private readonly db: DatabaseService,
    private readonly flags: FeatureFlagsService,
  ) {}

  onModuleInit() {
    this.cleanupTimer = setInterval(
      () => void this.cleanupUnreferenced().catch(() => {}),
      6 * 60 * 60 * 1000,
    );
    this.cleanupTimer.unref();
    void this.cleanupUnreferenced().catch(() => {});
  }

  onModuleDestroy() {
    if (this.cleanupTimer) clearInterval(this.cleanupTimer);
  }

  private async cleanupUnreferenced() {
    const result = await this.db.query<{ id: string }>(
      `select f.id from uploads f
       where f.created_at < now() - ($1::int * interval '1 day')
         and not exists (select 1 from messages m where m.media=f.id)
         and not exists (select 1 from stories s where s.media=f.id)
         and not exists (select 1 from posts p where f.id=any(p.media))
         and not exists (select 1 from users u where u.avatar_asset='media/'||f.id)
       limit 500`,
      [this.retentionDays],
    );
    for (const row of result.rows) {
      try {
        if (this.store) await this.store.removeObject(this.bucket, row.id);
        else await unlink(join(this.root, row.id));
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code !== 'ENOENT') continue;
      }
      await this.db.query(
        `delete from uploads f where f.id=$1
         and not exists (select 1 from messages m where m.media=f.id)
         and not exists (select 1 from stories s where s.media=f.id)
         and not exists (select 1 from posts p where f.id=any(p.media))
         and not exists (select 1 from users u where u.avatar_asset='media/'||f.id)`,
        [row.id],
      );
    }
  }

  @Post(':kind')
  @UseInterceptors(
    FileInterceptor('file', {
      limits: { fileSize: sizeLimit, files: 1, fields: 1 },
    }),
  )
  async upload(
    @Actor() owner: string,
    @Param('kind') key: string,
    @UploadedFile() file: Express.Multer.File,
  ) {
    this.flags.require('social.chat.media', owner);
    const kind = parse(z.enum(['image', 'file', 'video', 'audio']), key);
    if (!file?.size) throw new BadRequestException('请选择非空文件');
    const id = randomUUID(),
      mime = detect(kind, file.buffer);
    const decoded = Buffer.from(file.originalname, 'latin1').toString('utf8');
    const name =
      (decoded.includes('�') ? file.originalname : decoded)
        .replace(/[\\/:*?"<>|\p{Cc}]/gu, '_')
        .slice(0, 150) || '文件';
    if (this.store) {
      if (!(await this.store.bucketExists(this.bucket)))
        await this.store.makeBucket(this.bucket);
      await this.store.putObject(this.bucket, id, file.buffer, file.size, {
        'Content-Type': mime,
      });
    } else {
      await mkdir(this.root, { recursive: true });
      await writeFile(join(this.root, id), file.buffer, { flag: 'wx' });
    }
    try {
      await this.db.query(
        'insert into uploads(id,owner,name,kind,mime,bytes) values($1,$2,$3,$4,$5,$6)',
        [id, owner, name, kind, mime, file.size],
      );
    } catch (error) {
      if (this.store) await this.store.removeObject(this.bucket, id);
      else await unlink(join(this.root, id));
      throw error;
    }
    return { id, name, kind, mime, bytes: file.size };
  }

  @Get(':key')
  async get(
    @Actor() id: string,
    @Param('key') key: string,
    @Headers('range') range: string | undefined,
    @Res({ passthrough: true }) res: Response,
  ) {
    parse(z.uuid(), key);
    const file = await one<Upload>(
      this.db,
      `select f.id,f.name,f.kind,f.bytes,f.mime from uploads f where f.id=$2 and (
 f.owner=$1 or exists(select 1 from users u where u.avatar_asset='media/'||f.id and not blocked($1,u.id))
 or exists(select 1 from messages m join participants p on p.chat=m.chat and p.member=$1
 join threads t on t.id=m.chat and t.closed_at is null left join message_actions a on a.message=m.id and a.member=$1
 where m.media=f.id and m.recalled_at is null and (a.saved or (m.seq>p.cleared and not coalesce(a.deleted,false))))
 or exists(select 1 from posts po where f.id=any(po.media) and may_read($1,po))
 or ($3::boolean and exists(select 1 from stories s where s.media=f.id and may_view_story($1,s))))`,
      [id, key, this.flags.evaluate('social.stories.view', id).enabled],
      '文件已过期或无权查看',
    );
    res.set({
      'X-Content-Type-Options': 'nosniff',
      'Cache-Control': 'private, no-store',
      'Accept-Ranges': 'bytes',
    });
    if (file.kind === 'file')
      res.set(
        'Content-Disposition',
        "attachment; filename*=UTF-8''" + encodeURIComponent(file.name),
      );
    let start = 0,
      end = file.bytes - 1;
    if (range) {
      const match = /^bytes=(\d*)-(\d*)$/.exec(range);
      if (!match || (!match[1] && !match[2])) {
        res.status(416).set('Content-Range', 'bytes */' + file.bytes);
        return;
      }
      start = match[1]
        ? Number(match[1])
        : Math.max(0, file.bytes - Number(match[2]));
      end = match[1] && match[2] ? Math.min(end, Number(match[2])) : end;
      if (start > end) {
        res.status(416).set('Content-Range', 'bytes */' + file.bytes);
        return;
      }
      res
        .status(206)
        .set('Content-Range', `bytes ${start}-${end}/${file.bytes}`);
    }
    const length = end - start + 1;
    try {
      const stream = this.store
        ? await this.store.getPartialObject(this.bucket, key, start, length)
        : createReadStream(join(this.root, key), { start, end });
      return new StreamableFile(stream, { type: file.mime, length });
    } catch {
      throw new NotFoundException('文件已过期');
    }
  }
}
