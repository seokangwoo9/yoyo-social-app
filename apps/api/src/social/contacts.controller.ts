import {
  BadRequestException,
  Body,
  ConflictException,
  Controller,
  ForbiddenException,
  Get,
  Param,
  Post,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { Actor, AuthGuard } from '../auth/auth.guard';
import { FeatureFlagsService } from '../feature-flags/feature-flags.service';
import { assertAllowed, one, parse, short, userKey } from '../common';
import { EventsService } from './events.service';
import { requireOption } from './decoration-catalog';
import { AccountLevelService } from '../account-level/account-level.service';
const asset = z.string().trim().max(120);
const settings = z
  .object({
    theme: z.enum(['system', 'light', 'dark']),
    appearance: z.number().int().min(0).max(2147483647),
    font: z.number().min(0.9).max(1.6),
    showStatus: z.boolean(),
    searchable: z.boolean(),
    requests: z.boolean(),
    direct: z.enum(['all', 'friends']),
    notifications: z.boolean(),
    details: z.boolean(),
    sound: z.boolean(),
    vibrate: z.boolean(),
    autoPlay: z.boolean(),
    readReceipts: z.boolean(),
    typing: z.boolean(),
    wallpaper: z.number().int().min(-1).max(2147483647),
  })
  .partial()
  .strict();
const profile = z
  .object({
    gender: z.enum(['男', '女', '保密', '']),
    area: z.string().max(40),
    birthday: z.string().max(10),
    tags: z.string().max(60),
    school: z.string().max(40),
    profession: z.string().max(35),
    cover: z.number().int().min(0).max(2147483647),
    hideLevel: z.boolean(),
  })
  .partial()
  .strict();

@Controller()
@UseGuards(AuthGuard)
export class ContactsController {
  constructor(
    private readonly db: DatabaseService,
    private readonly flags: FeatureFlagsService,
    private readonly events: EventsService,
    private readonly levels: AccountLevelService,
  ) {}

  @Post('profile')
  async update(@Actor() id: string, @Body() raw: unknown) {
    const b = parse(
      z
        .object({
          displayName: short(24),
          avatarAsset: asset,
          bio: z.string().trim().max(120),
          status: short(16),
          profile,
          settings,
        })
        .partial()
        .strict(),
      raw,
    );
    if (Object.keys(b).some((k) => k !== 'settings'))
      this.flags.require('social.profile.edit', id);
    if (
      b.status ||
      b.avatarAsset ||
      b.profile?.cover !== undefined ||
      b.settings?.wallpaper !== undefined ||
      b.settings?.appearance !== undefined
    ) {
      const current = await one<{
        status: string;
        avatar_asset: string;
        profile: { cover?: number };
        settings: { wallpaper?: number; appearance?: number };
      }>(
        this.db,
        'select status,avatar_asset,profile,settings from users where id=$1',
        [id],
      );
      if (b.status)
        await requireOption(this.db, 'status', b.status, current.status);
      if (b.avatarAsset !== undefined && !b.avatarAsset.startsWith('media/'))
        await requireOption(
          this.db,
          'face',
          b.avatarAsset,
          current.avatar_asset,
        );
      const check = async (
        value: number | undefined,
        previous: number | undefined,
        type: 'banner' | 'wall' | 'theme',
      ) => {
        if (
          value === undefined ||
          value === previous ||
          (type === 'wall' && value === -1) ||
          (type === 'theme' && value === 0)
        )
          return;
        const valid = await this.db.query(
          `select 1 from decoration_collections where status='published' and
          case when $2='theme' then id=$1 and banner_asset is not null
            else background_id=$1 and case when $2='wall' then wall_asset is not null else banner_asset is not null end end
          union all select 1 from content_items where kind='cover' and status='published' and id=$1 and $2<>'theme'`,
          [value, type],
        );
        if (!valid.rowCount)
          throw new BadRequestException('背景或主题已下架，请重新选择');
      };
      await check(b.profile?.cover, current.profile.cover, 'banner');
      await check(b.settings?.wallpaper, current.settings.wallpaper, 'wall');
      await check(b.settings?.appearance, current.settings.appearance, 'theme');
    }
    if (b.avatarAsset?.startsWith('media/'))
      await one(
        this.db,
        "select id from uploads where id=$1 and owner=$2 and kind='image'",
        [b.avatarAsset.slice(6), id],
        '请重新选择头像',
      );
    await this.db.transaction(async (tx) => {
      const before = await one<{
        display_name: string;
        avatar_asset: string | null;
        bio: string;
      }>(
        tx,
        'select display_name,avatar_asset,bio from users where id=$1 for update',
        [id],
      );
      const completed = await one<{
        display_name: string;
        avatar_asset: string | null;
        bio: string;
      }>(
        tx,
        `update users set display_name=coalesce($2,display_name),avatar_asset=coalesce($3,avatar_asset),
 bio=coalesce($4,bio),status=coalesce($5,status),profile=profile||$6::jsonb,settings=settings||$7::jsonb where id=$1
 returning display_name,avatar_asset,bio`,
        [
          id,
          b.displayName,
          b.avatarAsset,
          b.bio,
          b.status,
          b.profile ?? {},
          b.settings ?? {},
        ],
      );
      const completedFields: Array<[string, string, boolean]> = [
        [
          'avatar',
          completed.avatar_asset ?? '',
          b.avatarAsset !== undefined &&
            before.avatar_asset !== completed.avatar_asset &&
            !!completed.avatar_asset,
        ],
        [
          'name',
          completed.display_name,
          b.displayName !== undefined &&
            before.display_name !== completed.display_name &&
            !!completed.display_name.trim(),
        ],
        ['bio', completed.bio, !before.bio.trim() && !!completed.bio.trim()],
      ];
      for (const [key, value, newlyCompleted] of completedFields) {
        if (!newlyCompleted) continue;
        await this.levels.award(tx, {
          eventId: `profile:${key}:${id}`,
          userId: id,
          source: `profile.${key}`,
          metadata: { value: value.slice(0, 80) },
        });
      }
    });
    await this.events.friends(id);
    return { ok: true };
  }

  @Post('users/:peer/like')
  async like(@Actor() id: string, @Param('peer') peer: string) {
    await assertAllowed(this.db, id, peer);
    this.flags.require('social.dynamic.comment', id);
    const result = await this.db.query(
      `insert into profile_likes(owner,visitor) values($1,$2)
 on conflict(owner,visitor,day) do update set total=profile_likes.total+1 where profile_likes.total<10`,
      [peer, id],
    );
    if (!result.rowCount) throw new BadRequestException('今天已经赞过 10 次了');
    this.events.send([id, peer]);
    return { ok: true };
  }

  @Get('profile/visitors')
  async fans(@Actor() id: string) {
    const result = await this.db.query(
      `select person($1,u) as person,coalesce(c.following,false) as follower,coalesce(l.total,0) as likes
 from users u left join connections c on c.owner=u.id and c.peer=$1
 left join lateral (select sum(total)::int as total from profile_likes where owner=$1 and visitor=u.id) l on true
 where (c.following or l.total>0) and not blocked($1,u.id) order by l.total desc nulls last limit 300`,
      [id],
    );
    return { data: result.rows };
  }

  @Post('contacts/request')
  async request(@Actor() id: string, @Body() raw: unknown) {
    this.flags.require('social.friends.add', id);
    const b = parse(
      z.object({ peer: userKey, note: z.string().trim().max(100).default('') }),
      raw,
    );
    if (b.peer === id) throw new BadRequestException('不能添加自己');
    const invitation = await this.db.transaction(async (tx) => {
      await tx.query(
        'select id from users where id in($1,$2) order by id for update',
        [id, b.peer],
      );
      await assertAllowed(tx, id, b.peer);
      const row = await one<{
        enabled: boolean;
        friend: boolean;
        official: boolean;
      }>(
        tx,
        `select coalesce(settings->>'requests','true')='true' as enabled,
 exists(select 1 from connections c where c.owner=$1 and c.peer=$2 and c.friend) as friend,
 official from users where id=$2 and suspended_at is null`,
        [id, b.peer],
      );
      if (row.official)
        throw new ForbiddenException('官方服务号不能添加为好友');
      if (row.friend) throw new ConflictException('你们已经是好友了');
      if (!row.enabled) throw new ForbiddenException('对方暂不接受好友申请');
      const { rows } = await tx.query<{ id: string }>(
        `insert into invitations(sender,recipient,note) values($1,$2,$3) on conflict do nothing returning id`,
        [id, b.peer, b.note],
      );
      if (!rows.length)
        throw new ConflictException('已有申请，请到新朋友中查看');
      return rows[0];
    });
    this.events.send([id, b.peer]);
    return invitation;
  }

  @Post('contacts/requests/:invite')
  async review(
    @Actor() id: string,
    @Param('invite') invite: string,
    @Body() raw: unknown,
  ) {
    const b = parse(
      z.object({
        accept: z.boolean(),
        note: z.string().trim().max(32).default(''),
        label: short(16).default('我的好友'),
      }),
      raw,
    );
    if (b.accept) this.flags.require('social.friends.add', id);
    const peer = await this.db.transaction(async (tx) => {
      const from = await one<{ sender: string }>(
        tx,
        `select sender from invitations where id=$1 and recipient=$2 and state='pending'`,
        [invite, id],
        '申请已处理',
      );
      await tx.query(
        'select id from users where id in($1,$2) order by id for update',
        [id, from.sender],
      );
      await assertAllowed(tx, id, from.sender);
      await one(
        tx,
        `update invitations set state=$3 where id=$1 and recipient=$2 and state='pending' returning id`,
        [invite, id, b.accept ? 'accepted' : 'rejected'],
        '申请已处理',
      );
      if (b.accept) {
        await tx.query(
          `insert into connections(owner,peer,friend,note,label) values($1,$2,true,$3,$4),($2,$1,true,'','我的好友')
 on conflict(owner,peer) do update set friend=true,note=excluded.note,label=excluded.label`,
          [id, from.sender, b.note, b.label],
        );
        if (b.label !== '我的好友')
          await tx.query(
            'insert into contact_labels(owner,label) values($1,$2) on conflict do nothing',
            [id, b.label],
          );
        const key = await one(tx, `select chat_key($1,$2) as id`, [
          id,
          from.sender,
        ]);
        await tx.query(
          "insert into threads(id,kind) values($1,'direct') on conflict do nothing",
          [key.id],
        );
        await tx.query(
          `insert into participants(chat,member) values($1,$2),($1,$3) on conflict do nothing`,
          [key.id, id, from.sender],
        );
        await tx.query(
          "insert into messages(chat,sender,body) values($1,$2,'我们已经是好友了，开始聊天吧！')",
          [key.id, id],
        );
        await this.levels.award(tx, {
          eventId: `friend:${id}:${from.sender}`,
          userId: id,
          source: 'friend.accepted',
          metadata: { peer: from.sender },
        });
        await this.levels.award(tx, {
          eventId: `friend:${from.sender}:${id}`,
          userId: from.sender,
          source: 'friend.accepted',
          metadata: { peer: id },
        });
      }
      return from.sender;
    });
    this.events.send([peer, id]);
    return { ok: true };
  }

  @Post('contacts/labels')
  async label(@Actor() id: string, @Body() raw: unknown) {
    const b = parse(
      z.object({
        label: short(16),
        rename: short(16).optional(),
        remove: z.boolean().default(false),
      }),
      raw,
    );
    if (b.label === '我的好友' || b.rename === '我的好友')
      throw new BadRequestException('默认分组不能修改');
    await this.db.transaction(async (tx) => {
      if (!b.remove) {
        const result = await tx.query(
          'insert into contact_labels(owner,label) values($1,$2) on conflict do nothing',
          [id, b.rename ?? b.label],
        );
        if (!result.rowCount) throw new ConflictException('该分组已存在');
      }
      if (b.rename || b.remove) {
        await one(
          tx,
          'delete from contact_labels where owner=$1 and label=$2 returning owner as id',
          [id, b.label],
        );
        await tx.query(
          'update connections set label=$3 where owner=$1 and label=$2',
          [id, b.label, b.remove ? '我的好友' : b.rename],
        );
      }
    });
    this.events.send([id]);
    return { ok: true };
  }

  @Post('contacts/:peer')
  async edit(
    @Actor() id: string,
    @Param('peer') peer: string,
    @Body() raw: unknown,
  ) {
    const b = parse(
      z
        .object({
          note: z.string().trim().max(32),
          label: short(16),
          starred: z.boolean(),
          following: z.boolean(),
          blocked: z.boolean(),
          remove: z.boolean(),
        })
        .partial()
        .strict(),
      raw,
    );
    if (id === peer) throw new BadRequestException('请选择其他用户');
    if (b.following) this.flags.require('social.contacts.follow', id);
    await this.db.transaction(async (tx) => {
      await tx.query(
        'select id from users where id in($1,$2) order by id for update',
        [id, peer],
      );
      const target = await one<{ id: string; official: boolean }>(
        tx,
        'select id,official from users where id=$1',
        [peer],
      );
      if (target.official)
        throw new ForbiddenException('官方服务号不属于好友关系');
      if (b.following || b.starred) await assertAllowed(tx, id, peer);
      if (b.remove || b.blocked) {
        await tx.query(
          `update connections set friend=false,starred=false,following=false,note='',label='我的好友'
 where (owner=$1 and peer=$2) or (owner=$2 and peer=$1)`,
          [id, peer],
        );
        await tx.query(
          `update invitations set state='cancelled' where state='pending' and
 ((sender=$1 and recipient=$2) or (sender=$2 and recipient=$1))`,
          [id, peer],
        );
        await tx.query(
          `update participants p set hidden=coalesce((select max(seq) from messages where chat=p.chat),0),
 marked=false where chat=chat_key($1,$2) and member=$1`,
          [id, peer],
        );
      }
      if (b.label && b.label !== '我的好友')
        await one(
          tx,
          'select owner as id from contact_labels where owner=$1 and label=$2',
          [id, b.label],
        );
      await tx.query(
        'insert into connections(owner,peer) values($1,$2) on conflict do nothing',
        [id, peer],
      );
      const edge = await one<{ friend: boolean }>(
        tx,
        'select friend from connections where owner=$1 and peer=$2',
        [id, peer],
      );
      if (!edge.friend && (b.starred || b.label || b.note))
        throw new ForbiddenException('请先添加好友');
      await tx.query(
        `update connections set note=coalesce($3,note),label=coalesce($4,label),starred=coalesce($5,starred),
 following=coalesce($6,following),blocked=coalesce($7,blocked) where owner=$1 and peer=$2`,
        [
          id,
          peer,
          b.note,
          b.label,
          b.starred,
          b.blocked ? false : b.following,
          b.blocked,
        ],
      );
    });
    this.events.send([id, peer]);
    return { ok: true };
  }
}
