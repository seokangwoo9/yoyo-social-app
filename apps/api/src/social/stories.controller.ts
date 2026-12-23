import {
  BadRequestException,
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Post,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { Actor, AuthGuard } from '../auth/auth.guard';
import { FeatureFlagsService } from '../feature-flags/feature-flags.service';
import { clientKey, one, parse } from '../common';
import { EventsService } from './events.service';
import { storiesSql } from './queries';
import { AccountLevelService } from '../account-level/account-level.service';

const unavailable = '限时动态已过期或无法查看';

@Controller('stories')
@UseGuards(AuthGuard)
export class StoriesController {
  constructor(
    private readonly db: DatabaseService,
    private readonly flags: FeatureFlagsService,
    private readonly events: EventsService,
    private readonly levels: AccountLevelService,
  ) {}

  @Get()
  async list(@Actor() id: string) {
    this.flags.require('social.stories.view', id);
    return { data: (await this.db.query(storiesSql, [id])).rows };
  }

  @Post()
  async create(@Actor() id: string, @Body() raw: unknown) {
    this.flags.require('social.stories.view', id);
    this.flags.require('social.stories.publish', id);
    this.flags.require('social.chat.media', id);
    const b = parse(
      z.object({
        media: z.uuid(),
        caption: z.string().trim().max(300, '说明最多 300 个字').default(''),
        visibility: z.enum(['friends', 'private']).default('friends'),
        effect: z
          .enum(['original', 'noir', 'gold', 'cool', 'rose'])
          .default('original'),
        muted: z.boolean().default(false),
        clientId: clientKey,
      }),
      raw,
    );
    const story = await this.db.transaction(async (tx) => {
      const file = await one<{ kind: string }>(
        tx,
        'select kind from uploads where id=$2 and owner=$1',
        [id, b.media],
        '文件已失效，请重新选择',
      );
      if (!['image', 'video'].includes(file.kind)) {
        throw new BadRequestException('限时动态只能使用照片或视频');
      }
      const created = await one<{ id: string; expires: string }>(
        tx,
        `insert into stories(owner,media,caption,visibility,client_id,effect,muted)
         values($1,$2,$3,$4,$5,$6,$7)
         on conflict(owner,client_id) do update set id=stories.id returning id,expires_at as expires`,
        [id, b.media, b.caption, b.visibility, b.clientId, b.effect, b.muted],
      );
      await this.levels.award(tx, {
        eventId: `story:${created.id}`,
        userId: id,
        source: 'story.post',
        metadata: { visibility: b.visibility },
      });
      return created;
    });
    if (b.visibility === 'friends') await this.events.friends(id);
    return story;
  }

  @Post(':story/view')
  async view(@Actor() id: string, @Param('story') story: string) {
    return this.viewOrLike(id, story);
  }

  @Post(':story/like')
  async like(
    @Actor() id: string,
    @Param('story') story: string,
    @Body() raw: unknown,
  ) {
    const { value } = parse(z.object({ value: z.boolean() }), raw);
    return this.viewOrLike(id, story, value);
  }

  private async viewOrLike(id: string, story: string, liked?: boolean) {
    this.flags.require('social.stories.view', id);
    return one(
      this.db,
      `insert into story_views(story,viewer,liked)
       select s.id,$1,coalesce($3::boolean,false) from stories s
        where s.id=$2 and s.owner<>$1 and may_view_story($1,s)
       on conflict(story,viewer) do update
        set viewed_at=now(),liked=coalesce($3::boolean,story_views.liked)
       returning true as ok,liked`,
      [id, parse(z.uuid(), story), liked],
      unavailable,
    );
  }

  @Get(':story/viewers')
  async viewers(@Actor() id: string, @Param('story') story: string) {
    this.flags.require('social.stories.view', id);
    const result = await one<{ data: unknown[] }>(
      this.db,
      `select coalesce((select jsonb_agg(jsonb_build_object(
         'person',person($1,u),'liked',v.liked,'time',v.viewed_at)
         order by v.viewed_at desc)
       from story_views v join users u on u.id=v.viewer
       where v.story=s.id and not blocked($1,v.viewer)),'[]'::jsonb) as data
       from stories s where s.owner=$1 and s.id=$2 and may_view_story($1,s)`,
      [id, parse(z.uuid(), story)],
      unavailable,
    );
    return result;
  }

  @Post(':story/delete')
  deleteFromApp(@Actor() id: string, @Param('story') story: string) {
    return this.remove(id, story);
  }

  @Delete(':story')
  async remove(@Actor() id: string, @Param('story') story: string) {
    const storyId = parse(z.uuid(), story);
    await this.db.transaction(async (tx) => {
      await one(
        tx,
        'select id from stories where id=$1 and owner=$2 for update',
        [storyId, id],
        '限时动态不存在或无权删除',
      );
      await this.levels.revokeAward(tx, `story:${storyId}`, '限时动态已删除');
      await one(
        tx,
        'delete from stories where id=$1 and owner=$2 returning id',
        [storyId, id],
        '限时动态不存在或无权删除',
      );
    });
    await this.events.friends(id);
    return { ok: true };
  }
}
