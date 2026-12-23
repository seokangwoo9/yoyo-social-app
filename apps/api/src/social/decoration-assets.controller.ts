import { Controller, Get, Param, Res } from '@nestjs/common';
import type { Response } from 'express';
import { DatabaseService, sandbox } from '../database/database.service';
import { ContentStorage } from './decoration-storage';
import { itemFields } from './decoration-catalog';

@Controller('content')
export class ContentController {
  constructor(
    private readonly db: DatabaseService,
    private readonly storage: ContentStorage,
  ) {}

  @Get('assets/:id')
  image(@Param('id') id: string, @Res({ passthrough: true }) res: Response) {
    return this.storage.serve(id, res);
  }

  @Get()
  async read(@Res({ passthrough: true }) res: Response) {
    res.set('Cache-Control', 'no-cache');
    // One MVCC snapshot ties the version to exactly the metadata delivered.
    const { rows } = await this.db
      .query(`select revision,(select config from operation_settings) as config,
      (select display_name from users where id='official-yoyo' and official) as "officialName",
      (select jsonb_agg(i) from (select ${itemFields} from content_items
        where released order by rank,id) i) as items,
      (select jsonb_agg(d) from (select id,style,background_id as "backgroundId",frame_asset as "frameAsset",
        bubble_asset as "bubbleAsset",(select width::float8/120 from decoration_assets where id=bubble_asset) as "bubbleScale",banner_asset as "bannerAsset",wall_asset as "wallAsset"
        from decoration_collections where released) d) as art
      from content_revision`);
    return rows[0] as { revision: string; items: object[]; art: object[] };
  }

  @Get('experiences')
  async experiences() {
    if (!sandbox) return { data: [] };
    const result = await this.db
      .query(`select id,display_name as name,number::text from users where password_hash is null
       and not official and suspended_at is null order by number`);
    return { data: result.rows };
  }
}
