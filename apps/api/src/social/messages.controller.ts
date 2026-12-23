import { requireOption } from './decoration-catalog';
import {
  BadRequestException,
  Body,
  Controller,
  ForbiddenException,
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
import { clientKey, one, parse, short, userKey, type Sql } from '../common';
import { EventsService } from './events.service';
import { ensureThread, maySend, membership } from './chat-policy';
import { messageFields, messageSource, visibleMessage } from './message-query';
import { AccountLevelService } from '../account-level/account-level.service';

const messageSchema = z.object({
  text: z.string().trim().max(5000, '单条消息最多 5000 字').default(''),
  clientId: clientKey,
  kind: z
    .enum([
      'text',
      'audio',
      'image',
      'video',
      'file',
      'sticker',
      'profile',
      'poll',
      'post',
      'story',
    ])
    .default('text'),
  mediaId: z.uuid().optional(),
  duration: z.number().int().min(0).max(3600).optional(),
  target: short(150).optional(),
  quote: short(120).optional(),
  forward: short(120).optional(),
  mentions: z.array(userKey).max(40).optional(),
  options: z.array(short(64)).min(2).max(10).optional(),
});
type Content = {
  kind: string;
  body: string;
  media?: string | null;
  extra: Record<string, unknown>;
};

@Controller()
@UseGuards(AuthGuard)
export class MessagesController {
  constructor(
    private readonly db: DatabaseService,
    private readonly flags: FeatureFlagsService,
    private readonly events: EventsService,
    private readonly levels: AccountLevelService,
  ) {}

  @Post('dialogs/:peer')
  async open(@Actor() id: string, @Param('peer') peer: string) {
    const key = await this.db.transaction(async (tx) =>
      ensureThread(tx, id, peer),
    );
    return { id: key };
  }

  @Get('chats/:chat/messages')
  async list(
    @Actor() id: string,
    @Param('chat') chat: string,
    @Query('before') before?: string,
    @Query('after') after?: string,
    @Query('q') q?: string,
    @Query('kind') kind?: string,
    @Query('sender') sender = '',
    @Query('from') from = '',
    @Query('until') until = '',
  ) {
    await membership(this.db, id, chat);
    const cursor = parse(
      z.coerce.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
      before || 0,
    );
    const start = parse(
      z.coerce.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
      after || 0,
    );
    const result = await this.db.query(
      `select ${messageFields} ${messageSource}
 where m.chat=$2 and ${visibleMessage} and ($3::bigint=0 or m.seq<$3) and m.seq>$4::bigint
 and ($5::text='' or (m.recalled_at is null and strpos(lower(m.body),lower($5))>0))
 and ($6::text='' or (m.recalled_at is null and m.kind=any(string_to_array($6,','))))
 and ($7::text='' or m.sender=$7) and ($8::timestamptz is null or m.sent_at>=$8) and ($9::timestamptz is null or m.sent_at<$9)
 order by m.seq desc limit 61`,
      [
        id,
        chat,
        cursor,
        start,
        q?.trim().slice(0, 120) ?? '',
        kind?.slice(0, 50) ?? '',
        sender ? parse(userKey, sender) : '',
        from ? parse(z.iso.datetime(), from) : null,
        until ? parse(z.iso.datetime(), until) : null,
      ],
    );
    const data = result.rows.slice(0, 60).reverse();
    // A successful history response is the delivery acknowledgement. Keeping
    // this cursor per participant lets retention distinguish delivered rows
    // from messages that still need to reach an offline member.
    if (data.length) {
      const highest = data.reduce(
        (max, row) => Math.max(max, Number(row.seq) || 0),
        0,
      );
      if (highest > 0)
        await this.db.query(
          'update participants set delivered=greatest(delivered,$3::bigint) where chat=$2 and member=$1',
          [id, chat, highest],
        );
    }
    return { data, more: result.rows.length > 60 };
  }

  @Get('history')
  async history(
    @Actor() id: string,
    @Query('q') q = '',
    @Query('kind') kind = '',
    @Query('before') before = '0',
  ) {
    const cursor = parse(
      z.coerce.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
      before || 0,
    );
    const result = await this.db.query(
      `select ${messageFields} ${messageSource}
 where m.recalled_at is null and ($4::bigint=0 or m.seq<$4) and
 case when $3='saved' then a.saved else ${visibleMessage} and ($3='' or m.kind=any(string_to_array($3,','))) end
 and ($2::text='' or strpos(lower(m.body),lower($2))>0)
 order by m.seq desc limit 61`,
      [id, q.trim().slice(0, 120), kind.slice(0, 50), cursor],
    );
    return { data: result.rows.slice(0, 60), more: result.rows.length > 60 };
  }

  @Post('inbox/read')
  async readAll(@Actor() id: string) {
    const result = await this.db.query(
      `update participants p set marked=false,seen=greatest(p.seen,coalesce((
 select max(m.seq) from messages m where m.chat=p.chat),0)) where p.member=$1 and (p.marked or exists(
 select 1 from messages x where x.chat=p.chat and x.seq>p.seen)) returning p.chat`,
      [id],
    );
    this.events.send([id]);
    await Promise.all(
      result.rows.map((p: { chat: string }) =>
        this.events.chat(p.chat, 'seen'),
      ),
    );
    return { count: result.rowCount };
  }

  @Post('chats/:chat/nudge')
  async nudge(
    @Actor() id: string,
    @Param('chat') chat: string,
    @Body() raw: unknown,
  ) {
    const { peer } = parse(z.object({ peer: userKey }), raw);
    const key = await this.db.transaction(async (tx) => {
      const m = await maySend(tx, this.flags, id, chat);
      if (m.kind === 'self')
        throw new BadRequestException('此会话不支持拍一拍');
      const user = await one<{ display_name: string; name: string }>(
        tx,
        `select a.display_name,b.display_name as name from users a
 join users b on b.id=$3 join participants p on p.chat=$2 and p.member=b.id
 where a.id=$1 and not blocked(a.id,b.id)`,
        [id, chat, peer],
        '成员不可用',
      );
      const recent = await tx.query(
        "select id from messages where chat=$1 and sender=$2 and kind='nudge' and sent_at>now()-interval '3 seconds'",
        [chat, id],
      );
      if (recent.rowCount)
        throw new BadRequestException('拍得太快了，休息一下吧');
      return one(
        tx,
        "insert into messages(chat,sender,kind,body,extra) values($1,$2,'nudge',$3,$4) returning id",
        [
          chat,
          id,
          user.display_name + ' 拍了拍 ' + (peer === id ? '自己' : user.name),
          { peer },
        ],
      );
    });
    await this.events.chat(chat);
    return key;
  }

  @Post('chats/:chat/preferences')
  async preferences(
    @Actor() id: string,
    @Param('chat') chat: string,
    @Body() raw: unknown,
  ) {
    const b = parse(
      z
        .object({
          muted: z.boolean(),
          pinned: z.boolean(),
          marked: z.boolean(),
          hide: z.boolean(),
          clear: z.boolean(),
          nickname: z.string().trim().max(24),
          read: z.number().int().nonnegative(),
        })
        .partial()
        .strict(),
      raw,
    );
    const changed = await this.db.transaction(async (tx) => {
      await membership(tx, id, chat, true);
      const latest = await one<{ seq: string }>(
        tx,
        `select coalesce(max(seq),0) as seq from messages where chat=$1`,
        [chat],
      );
      const seq = Number(latest.seq);
      const read =
        b.clear || b.hide || b.marked === false
          ? seq
          : Math.min(b.read ?? 0, seq);
      const result = await tx.query(
        `update participants set
 muted=coalesce($3,muted),pinned=coalesce($4,pinned),nickname=coalesce($5,nickname),
 marked=case when $6::boolean or $7 or $8::bigint>0 then false else coalesce($9,marked) end,
 seen=greatest(seen,$8),cleared=case when $6 then $10 else cleared end,hidden=case when $7 then $10
 when $7=false then -1 else hidden end
 where member=$1 and chat=$2 and ($8=0 or seen<$8 or marked or $6 or $7)`,
        [
          id,
          chat,
          b.muted,
          b.pinned,
          b.nickname,
          !!b.clear,
          b.hide,
          read,
          b.marked,
          seq,
        ],
      );
      return !!result.rowCount;
    });
    if (changed && b.read !== undefined) await this.events.chat(chat, 'seen');
    else if (changed) this.events.send([id]);
    return { ok: true };
  }

  @Post('chats/:chat/messages')
  async send(
    @Actor() id: string,
    @Param('chat') chat: string,
    @Body() raw: unknown,
  ) {
    const b = parse(messageSchema, raw);
    const result = await this.db.transaction(async (tx) => {
      const member = await maySend(tx, this.flags, id, chat);
      if (b.clientId) {
        const duplicate = await tx.query<{ id: string; seq: number }>(
          'select id,seq::int from messages where sender=$1 and chat=$2 and client_id=$3',
          [id, chat, b.clientId],
        );
        if (duplicate.rowCount) return duplicate.rows[0];
      }
      if (b.quote)
        await one(
          tx,
          `select m.id ${messageSource} where m.chat=$2 and m.id=$3 and m.recalled_at is null and ${visibleMessage}`,
          [id, chat, b.quote],
          '引用的消息已不可用',
        );
      const content = await this.content(tx, id, b);
      if (content.media) this.flags.require('social.chat.media', id);
      if (content.kind === 'story') {
        this.flags.require('social.stories.view', id);
        await one(
          tx,
          `select s.id from stories s where s.id=$2 and may_view_story($1,s)
          and exists(select 1 from participants p where p.chat=$3 and p.member=s.owner)
          and exists(select 1 from threads t where t.id=$3 and t.kind='direct')`,
          [id, content.extra.target, chat],
          '限时动态已过期或无法回复',
        );
      }
      if (!b.forward && b.mentions?.length && member.kind === 'group') {
        const mentions = new Set(b.mentions);
        if (mentions.has('all') && member.role === 'member')
          throw new ForbiddenException('只有管理员可以提醒全体成员');
        const valid = await tx.query<{ member: string }>(
          'select member from participants where chat=$1 and member=any($2)',
          [chat, b.mentions],
        );
        content.extra.mentions = mentions.has('all')
          ? ['all']
          : valid.rows.map((r) => r.member);
      }
      const message = await one<{ id: string; seq: number }>(
        tx,
        `insert into messages(chat,sender,kind,body,media,extra,quoted,client_id)
 values($1,$2,$3,$4,$5,$6,$7,$8) returning id,seq::int`,
        [
          chat,
          id,
          content.kind,
          content.body,
          content.media,
          content.extra,
          b.quote,
          b.clientId,
        ],
      );
      await tx.query(
        'update participants set seen=$3,marked=false,hidden=-1 where chat=$1 and member=$2',
        [chat, id, message.seq],
      );
      if (content.kind === 'text' && content.body.trim()) {
        await this.levels.award(tx, {
          eventId: `message:${message.id}`,
          userId: id,
          source: 'message.sent',
          metadata: { chat },
        });
      }
      return message;
    });
    await this.events.chat(chat);
    return result;
  }

  private async content(
    db: Sql,
    id: string,
    b: z.infer<typeof messageSchema>,
  ): Promise<Content> {
    if (b.forward) {
      const copy = await one<Content>(
        db,
        `select m.body,m.kind,m.media,m.extra-'mentions' as extra ${messageSource}
 where m.id=$2 and m.recalled_at is null and (${visibleMessage} or a.saved)`,
        [id, b.forward],
        '消息已失效',
      );
      if (
        ['poll', 'system', 'call', 'nudge', 'story', 'room'].includes(copy.kind)
      )
        throw new BadRequestException('此消息不能转发');
      if (copy.extra.official) {
        if (typeof copy.extra.title === 'string' && copy.extra.title)
          copy.body = copy.extra.title + '\n' + copy.body;
        copy.extra = {};
      }
      if (copy.kind === 'post') {
        await one(db, 'select id from posts p where id=$2 and may_read($1,p)', [
          id,
          copy.extra.target,
        ]);
        copy.body = '空间动态';
      }
      return copy;
    }
    const result: Content = { kind: b.kind, body: b.text, extra: {} };
    if (['image', 'file', 'audio', 'video'].includes(b.kind)) {
      const f = await one<{ name: string; id: string }>(
        db,
        'select id,name from uploads where owner=$1 and id=$2 and kind=$3',
        [id, b.mediaId, b.kind],
        '请重新上传文件',
      );
      result.media = f.id;
      result.body = f.name;
      result.extra = { duration: b.duration ?? 0 };
    } else if (b.kind === 'profile') {
      const person = await one<{ display_name: string }>(
        db,
        'select display_name from users where id=$2 and not blocked($1,id)',
        [id, b.target],
      );
      result.body = person.display_name;
      result.extra = { target: b.target };
    } else if (b.kind === 'story') {
      result.body = parse(short(500), b.text);
      result.extra = { target: parse(z.uuid(), b.target) };
    } else if (b.kind === 'post') {
      // Never persist a preview that could outlive the author's privacy setting.
      await one(db, 'select id from posts p where id=$2 and may_read($1,p)', [
        id,
        b.target,
      ]);
      result.body = '空间动态';
      result.extra = { target: b.target };
    } else if (b.kind === 'poll') {
      if (
        !b.options ||
        new Set(b.options).size !== b.options.length ||
        !b.text ||
        b.text.length > 120
      )
        throw new BadRequestException('请填写投票主题和不同的选项');
      result.extra = { options: b.options };
    } else if (b.kind === 'sticker') {
      result.body = parse(z.string().regex(/^(0|[1-9]\d{0,8})$/), b.text);
      const sticker = await db.query<{ asset: string }>(
        "select asset from content_items where kind='sticker' and id=$1 and status='published' for share",
        [result.body],
      );
      if (!sticker.rowCount)
        throw new BadRequestException('贴纸已下架，请重新选择');
      result.extra = { asset: sticker.rows[0].asset };
    } else if (!b.text) throw new BadRequestException('不能发送空消息');
    return result;
  }

  @Post('messages/:message/action')
  async action(
    @Actor() id: string,
    @Param('message') message: string,
    @Body() raw: unknown,
  ) {
    const b = parse(
      z.discriminatedUnion('action', [
        z.object({ action: z.literal('delete') }),
        z.object({ action: z.literal('recall') }),
        z.object({ action: z.literal('save'), value: z.boolean() }),
        z.object({ action: z.literal('react'), emoji: z.string().max(12) }),
        z.object({
          action: z.literal('vote'),
          choice: z.number().int().nonnegative(),
        }),
      ]),
      raw,
    );
    if (b.action === 'save' && b.value)
      this.flags.require('social.collections', id);
    const chat = await this.db.transaction(async (tx) => {
      const messageRow = await one<{
        chat: string;
        kind: string;
        valid: boolean;
        mine: boolean;
        choices: number;
        recalled: boolean;
        role: string;
        authorRole: string;
      }>(
        tx,
        `select m.chat,m.kind,m.sent_at>now()-interval '2 minutes' as valid,
 m.sender=$1 as mine,m.recalled_at is not null as recalled,me.role,p.role as "authorRole",jsonb_array_length(m.extra->'options') as choices
 ${messageSource} where m.id=$2 and (${visibleMessage} or a.saved) for update of m`,
        [id, message],
        '消息已删除或无权限',
      );
      const m = messageRow;
      if (b.action === 'recall') {
        if (
          m.kind === 'system' ||
          (m.mine
            ? !m.valid
            : m.role !== 'owner' &&
              !(m.role === 'admin' && m.authorRole === 'member'))
        )
          throw new ForbiddenException(
            m.mine ? '超过 2 分钟，无法撤回' : '无权撤回此消息',
          );
        await tx.query(
          "update messages set recalled_at=now(),body='',media=null,extra='{}' where id=$1",
          [message],
        );
        await tx.query(
          'delete from message_actions where message=$1 and not deleted',
          [message],
        );
        await tx.query('delete from votes where message=$1', [message]);
      } else if (b.action === 'vote') {
        if (m.recalled || m.kind !== 'poll' || b.choice >= m.choices)
          throw new BadRequestException('无效的投票选项');
        this.flags.require('social.groups.send', id);
        await tx.query(
          `insert into votes(message,member,choice) values($1,$2,$3)
 on conflict(message,member) do update set choice=excluded.choice`,
          [message, id, b.choice],
        );
      } else {
        if (m.recalled && b.action !== 'delete')
          throw new BadRequestException('消息已撤回');
        if (b.action === 'react' && b.emoji)
          await requireOption(tx, 'reaction', b.emoji);
        if (b.action === 'react')
          this.flags.require(
            m.chat.startsWith('dm:')
              ? 'social.chat.direct'
              : 'social.groups.send',
            id,
          );
        await tx.query(
          `insert into message_actions(member,message,deleted,saved,reaction)
 values($1,$2,$3,coalesce($4::boolean,false),coalesce($5::text,''))
 on conflict(member,message) do update set deleted=message_actions.deleted or $3,
 saved=coalesce($4,message_actions.saved),reaction=coalesce($5,message_actions.reaction)`,
          [
            id,
            message,
            b.action === 'delete',
            b.action === 'save' ? b.value : null,
            b.action === 'react' ? b.emoji : null,
          ],
        );
      }
      return m.chat;
    });
    if (b.action === 'save' || b.action === 'delete')
      this.events.send([id], 'chat', chat);
    else await this.events.chat(chat);
    return { ok: true };
  }

  // Keep existing clients on the same thread history during upgrades.
  @Get('conversations/:peer/messages')
  async legacyRead(@Actor() id: string, @Param('peer') peer: string) {
    const { id: chat } = await this.open(id, peer);
    const result = await this.list(id, chat);
    const last = result.data.at(-1) as { seq: number } | undefined;
    if (last) await this.preferences(id, chat, { read: last.seq });
    return result;
  }
  @Post('conversations/:peer/messages')
  async legacySend(
    @Actor() id: string,
    @Param('peer') peer: string,
    @Body() body: unknown,
  ) {
    const { id: chat } = await this.open(id, peer);
    const result = await this.send(id, chat, body);
    return one(
      this.db,
      `select ${messageFields} ${messageSource} where m.id=$2`,
      [id, result.id],
    );
  }
}
