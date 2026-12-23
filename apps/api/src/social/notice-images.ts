import {
  Injectable,
  BadRequestException,
  NotFoundException,
  StreamableFile,
  Controller,
  UseGuards,
  Param,
  Res,
  Get,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import type { Response } from 'express';
import { z } from 'zod';
import { Actor, AuthGuard } from '../auth/auth.guard';
import { DatabaseService } from '../database/database.service';
import { ContentFiles } from '../database/content-files';
import { inspect } from './decoration-storage';
import { one, parse } from '../common';

@Injectable()
export class NoticeImages {
  private readonly files = new ContentFiles();
  constructor(private readonly db: DatabaseService) {}
  async add(file: Express.Multer.File, actor: string) {
    if (!file?.size) throw new BadRequestException('请选择图片');
    const { width, height, mime } = await inspect('notice', file.buffer);
    const id = randomUUID();
    const key = await this.files.put(id, file.buffer, mime);
    try {
      await this.db.query(
        'insert into notice_images(id,storage_key,mime,width,height,bytes,actor) values($1,$2,$3,$4,$5,$6,$7)',
        [id, key, mime, width, height, file.size, actor],
      );
      return { id, width, height };
    } catch (error) {
      await this.files.discard(key).catch(() => undefined);
      throw error;
    }
  }
  async read(raw: string, res: Response, user: string | null) {
    const id = parse(z.uuid(), raw);
    const row = await one<{ key: string; mime: string; bytes: number }>(
      this.db,
      `select storage_key as key,mime,bytes from notice_images i where id=$1 and ($2::text is null or exists(
       select 1 from notice_batches b join messages m on m.chat=chat_key('official-yoyo',$2)
       and m.sender='official-yoyo' and m.client_id='official:'||b.id::text||':'||$2
       where b.image=i.id and (b.recipient=$2 or b.recipient is null) and m.recalled_at is null
       and not exists(select 1 from message_actions a where a.message=m.id and a.member=$2 and a.deleted)
     ))`,
      [id, user],
      '未找到图片',
    );
    try {
      const stream = await this.files.get(row.key);
      res.set({
        'Cache-Control': 'private, no-store',
        'X-Content-Type-Options': 'nosniff',
      });
      return new StreamableFile(stream, { type: row.mime, length: row.bytes });
    } catch {
      throw new NotFoundException('图片文件不存在');
    }
  }
}

@Controller('official')
@UseGuards(AuthGuard)
export class NoticeMediaController {
  constructor(private readonly images: NoticeImages) {}
  @Get('images/:id')
  image(
    @Param('id') id: string,
    @Res({ passthrough: true }) res: Response,
    @Actor() user: string,
  ) {
    return this.images.read(id, res, user);
  }
}
