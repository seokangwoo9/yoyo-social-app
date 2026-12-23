import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Param,
  Post,
  Query,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { Actor, AuthGuard } from '../auth/auth.guard';
import { FeatureFlagsService } from '../feature-flags/feature-flags.service';
import { clientKey, notify, one, parse, short } from '../common';
import { EventsService } from './events.service';
import { AccountLevelService } from '../account-level/account-level.service';

const visibility = z.enum(['friends', 'public', 'private']);
const reaction = z.enum(['like', 'love', 'laugh', 'wow', 'sad', 'angry']);
const fields = `p.id,p.body,p.visibility,p.album,p.created_at as time,person($1,u) as person,
 p.owner=$1 as mine,a.liked,a.saved,a.reaction,p.shared,
 case when s.id is not null then jsonb_build_object('id',s.id,'body',s.body,'person',person($1,su)) end as original,
 (select jsonb_agg(jsonb_build_object('id',f.id,'name',f.name,'kind',f.kind,'mime',f.mime) order by array_position(p.media,f.id))
 from uploads f where f.id=any(p.media)) as media,
 (select coalesce(jsonb_agg(person($1,l)), '[]'::jsonb) from post_actions la join users l on la.member=l.id
 where la.post=p.id and la.liked and not blocked($1,la.member)) as likes,
 (select coalesce(jsonb_agg(jsonb_build_object('reaction',r.reaction,'count',r.total) order by r.reaction), '[]'::jsonb)
  from (select reaction,count(*)::int as total from post_actions
        where post=p.id and reaction<>'' group by reaction) r) as reactions,
 (select jsonb_agg(jsonb_build_object('id',c.id,'body',c.body,'time',c.created_at,'person',person($1,cu),
 'reply',case when b.id is not null then person($1,b) end,'mine',c.author=$1) order by c.created_at)
 from comments c join users cu on c.author=cu.id left join comments parent on c.reply_to=parent.id
 left join users b on parent.author=b.id and not blocked($1,b.id)
 where c.post=p.id and not blocked($1,c.author)) as comments`;

@Controller('posts')
@UseGuards(AuthGuard)
export class FeedController {
  constructor(
    private readonly db: DatabaseService,
    private readonly flags: FeatureFlagsService,
    private readonly events: EventsService,
    private readonly levels: AccountLevelService,
  ) {}

  @Get()
  async feed(
    @Actor() id: string,
    @Query('owner') owner = '',
    @Query('scope') scope = 'feed',
    @Query('before') before = '',
    @Query('post') post = '',
  ) {
    const query = `select ${fields} from posts p join users u on u.id=p.owner left join post_actions a on a.post=p.id and a.member=$1
 left join posts s on s.id=p.shared and may_read($1,s) left join users su on su.id=s.owner
 where may_read($1,p)
 and ($5='' or p.id=$5)
 and ($2='' or p.owner=$2)
 and ($4='' or (p.created_at,p.id)<(select created_at,id from posts where id=$4))
 and ($3<>'saved' or a.saved)
 and ($3<>'album' or cardinality(p.media)>0)
 and ($3<>'discover' or p.visibility='public')
 and ($5<>'' or $2<>'' or $3 in ('discover','saved') or (
   p.owner<>$1 and exists (
     select 1 from connections c where c.owner=$1 and c.peer=p.owner and c.friend and not c.blocked)))
 order by p.created_at desc,p.id desc limit 31`;
    const result = await this.db.query(query, [id, owner, scope, before, post]);
    return { data: result.rows.slice(0, 30), more: result.rows.length > 30 };
  }

  @Post()
  async create(@Actor() id: string, @Body() raw: unknown) {
    this.flags.require('social.dynamic.publish', id);
    const b = parse(
      z.object({
        text: z.string().trim().max(3000).default(''),
        visibility: visibility.default('friends'),
        media: z.array(z.uuid()).max(9).default([]),
        album: z.string().trim().max(30).default(''),
        shared: short(120).optional(),
        clientId: clientKey,
      }),
      raw,
    );
    if (!b.media.length && !b.text && !b.shared)
      throw new BadRequestException('先写点什么吧');
    const post = await this.db.transaction(async (tx) => {
      if (b.media.length) {
        this.flags.require('social.chat.media', id);
        const files = await tx.query(
          "select id from uploads where owner=$1 and id=any($2) and kind<>'file'",
          [id, b.media],
        );
        if (files.rowCount !== b.media.length)
          throw new BadRequestException('文件不可用，请重新选择');
      }
      if (b.shared)
        await one(tx, 'select id from posts p where id=$2 and may_read($1,p)', [
          id,
          b.shared,
        ]);
      const created = await one<{ id: string }>(
        tx,
        `insert into posts(owner,body,media,album,visibility,shared,client_id) values($1,$2,$3,$4,$5,$6,$7)
 on conflict(owner,client_id) do update set id=posts.id returning id`,
        [id, b.text, b.media, b.album, b.visibility, b.shared, b.clientId],
      );
      await this.levels.award(tx, {
        eventId: `post:${created.id}`,
        userId: id,
        source: 'space.post',
        metadata: { visibility: b.visibility },
      });
      return created;
    });
    await this.events.friends(id);
    return post;
  }

  @Post(':post/action')
  async update(
    @Actor() id: string,
    @Param('post') post: string,
    @Body() raw: unknown,
  ) {
    const b = parse(
      z.discriminatedUnion('action', [
        z.object({ action: z.literal('delete') }),
        z.object({ action: z.literal('visibility'), value: visibility }),
        z.object({ action: z.literal('save'), value: z.boolean() }),
        z.object({ action: z.literal('like'), value: z.boolean() }),
        z.object({ action: z.literal('reaction'), value: reaction.nullable() }),
        z.object({
          action: z.literal('comment'),
          text: short(500),
          reply: short(80).optional(),
        }),
        z.object({ action: z.literal('remove'), comment: short(80) }),
      ]),
      raw,
    );
    if (['like', 'reaction', 'comment'].includes(b.action))
      this.flags.require('social.dynamic.comment', id);
    if (b.action === 'save' && b.value)
      this.flags.require('social.collections', id);
    const owner = await this.db.transaction(async (tx) => {
      const author = await one<{ owner: string }>(
        tx,
        'select owner from posts p where id=$2 and may_read($1,p) for update',
        [id, post],
        '动态不存在或无权查看',
      );
      switch (b.action) {
        case 'delete': {
          await this.levels.revokeAward(tx, `post:${post}`, '空间动态已删除');
          const comments = await tx.query<{ id: string }>(
            'select id from comments where post=$1',
            [post],
          );
          for (const comment of comments.rows)
            await this.levels.revokeAward(
              tx,
              `comment:${comment.id}`,
              '所属空间动态已删除',
            );
          await one(
            tx,
            'delete from posts where id=$1 and owner=$2 returning id',
            [post, id],
          );
          await tx.query("delete from events where target=$1 and kind='post'", [
            post,
          ]);
          break;
        }
        case 'visibility':
          await one(
            tx,
            'update posts set visibility=$3 where id=$1 and owner=$2 returning id',
            [post, id, b.value],
          );
          break;
        case 'comment': {
          let recipient = author.owner;
          if (b.reply) {
            const parent = await one<{ author: string }>(
              tx,
              'select author from comments where id=$1 and post=$2 and not blocked($3,author)',
              [b.reply, post, id],
            );
            recipient = parent.author;
          }
          const comment = await one<{ id: string }>(
            tx,
            'insert into comments(post,author,body,reply_to) values($1,$2,$3,$4) returning id',
            [post, id, b.text, b.reply],
          );
          if (recipient !== id)
            await this.levels.award(tx, {
              eventId: `comment:${comment.id}`,
              userId: recipient,
              source: 'comment.received',
              metadata: { post, author: id },
            });
          await notify(
            tx,
            recipient,
            id,
            'post',
            post,
            b.reply ? '回复了你的评论' : '评论了你的说说',
          );
          break;
        }
        case 'remove':
          await this.levels.revokeAward(
            tx,
            `comment:${b.comment}`,
            '空间评论已删除',
          );
          await one(
            tx,
            'delete from comments where id=$1 and post=$2 and ($3=author or $3=$4::text) returning id',
            [b.comment, post, id, author.owner],
          );
          break;
        case 'like': {
          const result = await tx.query(
            `insert into post_actions(member,post,liked,reaction) values($1,$2,$3,case when $3 then 'like' else '' end)
 on conflict(member,post) do update set liked=excluded.liked,reaction=case when excluded.liked then 'like' else '' end`,
            [id, post, b.value],
          );
          if (result.rowCount && b.value)
            await notify(tx, author.owner, id, 'post', post, '赞了你的说说');
          break;
        }
        case 'reaction': {
          const value = b.value ?? '';
          const result = await tx.query(
            `insert into post_actions(member,post,liked,reaction) values($1,$2,$3,$4)
 on conflict(member,post) do update set liked=excluded.liked,reaction=excluded.reaction`,
            [id, post, value === 'like', value],
          );
          if (result.rowCount && value)
            await notify(tx, author.owner, id, 'post', post, '表态了你的说说');
          break;
        }
        case 'save':
          await tx.query(
            `insert into post_actions(member,post,saved) values($1,$2,$3)
 on conflict(member,post) do update set saved=excluded.saved`,
            [id, post, b.value],
          );
          break;
      }
      return author.owner;
    });
    if (b.action !== 'save') await this.events.friends(owner);
    this.events.send([id]);
    return { ok: true };
  }
}
