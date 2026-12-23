import { seedContent, importSeedFiles } from './content-seed';
import {
  Injectable,
  Logger,
  OnModuleDestroy,
  OnModuleInit,
} from '@nestjs/common';
import { Pool, PoolClient, QueryResultRow } from 'pg';
import { initialNotices, noticeSchema } from './notice-schema';
import { socialSchema } from './social-schema';
import { sampleData } from './sample-data';
import { importHistory } from './import-history';

export const sandbox =
  process.env.NODE_ENV !== 'production' && process.env.YOYO_SANDBOX !== 'false';

export const pointsEnabled =
  sandbox || process.env.YOYO_POINTS_ENABLED === 'true';

@Injectable()
export class DatabaseService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(DatabaseService.name);
  private retentionTimer?: NodeJS.Timeout;
  private readonly retentionDays = Math.max(
    1,
    Number.parseInt(process.env.YOYO_MESSAGE_RETENTION_DAYS ?? '90', 10) || 90,
  );
  private readonly pool = new Pool({
    options:
      process.env.NODE_ENV === 'test' &&
      /^yoyo_test_[a-z0-9_]+$/.test(process.env.YOYO_TEST_SCHEMA ?? '')
        ? '-c search_path=' + process.env.YOYO_TEST_SCHEMA
        : undefined,
    host: process.env.POSTGRES_HOST ?? 'localhost',
    port: Number(process.env.POSTGRES_PORT ?? 15432),
    database: process.env.POSTGRES_DB ?? 'yoyo',
    user: process.env.POSTGRES_USER ?? 'yoyo',
    password: process.env.POSTGRES_PASSWORD ?? 'yoyo_dev_password',
    max: Number(process.env.POSTGRES_POOL_SIZE ?? 10),
  });

  async onModuleInit() {
    for (let attempt = 1; attempt <= 8; attempt += 1) {
      try {
        await this.pool.query('select 1');
        await this.migrate();
        await this.applyMessageRetention();
        this.retentionTimer = setInterval(
          () =>
            void this.applyMessageRetention().catch((error) =>
              this.logger.warn(`Message retention failed: ${String(error)}`),
            ),
          6 * 60 * 60 * 1000,
        );
        this.retentionTimer.unref();
        this.logger.log('PostgreSQL connected and schema ready');
        return;
      } catch (error) {
        if (attempt === 8) throw error;
        this.logger.warn(`PostgreSQL is not ready, retry ${attempt}/7`);
        await new Promise((resolve) => setTimeout(resolve, 1000));
      }
    }
  }

  async onModuleDestroy() {
    if (this.retentionTimer) clearInterval(this.retentionTimer);
    await this.pool.end();
  }

  /**
   * Remove only messages older than the retention window that every current
   * recipient has acknowledged. A sender does not block their own message.
   * Undelivered rows therefore remain available for a later reconnect.
   */
  private async applyMessageRetention() {
    const result = await this.pool.query(
      `delete from messages m
       where m.sent_at < now() - ($1::int * interval '1 day')
         and coalesce(m.extra->>'official','false') <> 'true'
         and not exists (
           select 1 from participants p
           where p.chat=m.chat and p.member<>m.sender and p.delivered<m.seq
         )`,
      [this.retentionDays],
    );
    if (result.rowCount)
      this.logger.log(
        `Message retention removed ${result.rowCount} delivered row(s) older than ${this.retentionDays} days`,
      );
  }

  query<T extends QueryResultRow = QueryResultRow>(
    text: string,
    values: unknown[] = [],
  ) {
    return this.pool.query<T>(text, values);
  }

  async transaction<T>(work: (tx: PoolClient) => Promise<T>): Promise<T> {
    const tx = await this.pool.connect();
    try {
      await tx.query('begin');
      const result = await work(tx);
      await tx.query('commit');
      return result;
    } catch (error) {
      await tx.query('rollback');
      throw error;
    } finally {
      tx.release();
    }
  }

  private async migrate() {
    await this.transaction(async (tx) => {
      await tx.query(
        "select pg_advisory_xact_lock(hashtext('yoyo.migrations'))",
      );
      await tx.query(`
      create table if not exists users (
        id text primary key,
        phone text unique,
        email text unique,
        display_name text not null,
        avatar_asset text not null default 'art/face0.webp',
        bio text not null default '',
        account_level integer not null default 1,
        created_at timestamptz not null default now()
      );
      create table if not exists sessions (
        token text primary key,
        user_id text not null references users(id) on delete cascade,
        expires_at timestamptz not null,
        created_at timestamptz not null default now()
      );
      create index if not exists sessions_user_idx on sessions(user_id);
      create table if not exists direct_messages (
        id text primary key,
        sender_id text not null references users(id),
        recipient_id text not null references users(id),
        body text not null,
        read_at timestamptz,
        created_at timestamptz not null default now()
      );
      create index if not exists direct_messages_idx on direct_messages(sender_id, recipient_id, created_at desc);
      create table if not exists wallets (
        user_id text primary key references users(id) on delete cascade,
        coins integer not null default 120
      );
      create table if not exists ledger_entries (
        id text primary key,
        user_id text not null references users(id),
        kind text not null,
        amount integer not null,
        metadata jsonb not null default '{}'::jsonb,
        created_at timestamptz not null default now()
      );
    `);

      await tx.query(socialSchema);
      const once = async (name: string, sql: string) => {
        const result = await tx.query(
          'insert into app_migrations(name) values($1) on conflict do nothing returning name',
          [name],
        );
        if (result.rowCount) await tx.query(sql);
      };
      // Seed data uses explicit collection IDs. Keep the auto-ID sequence
      // above every existing row so later admin-created records stay unique.
      await tx.query(`
        select setval(
          'decoration_collection_ids',
          greatest(coalesce((select max(id) from decoration_collections), 5) + 1, 6),
          false
        )
      `);
      await tx.query(noticeSchema);
      await once(
        'account-level-v1',
        `insert into account_level_settings(singleton,max_level,enabled)
         values(true,100,true) on conflict(singleton) do nothing;
         insert into account_level_rules(level,required_xp)
         select level,case when level=1 then 0 else round(100*power(level-1,1.65))::bigint end
         from generate_series(1,100) level on conflict(level) do nothing;
         insert into account_xp_rules(key,label,xp,daily_limit) values
           ('profile.avatar','完善头像',100,null),
           ('profile.name','完善昵称',100,null),
           ('profile.bio','完善简介',100,null),
           ('daily.login','每日登录',10,10),
           ('message.sent','发送有效聊天消息',1,20),
           ('friend.accepted','建立好友关系',20,null),
           ('space.post','发布空间动态',10,30),
           ('story.post','发布限时动态',5,15),
           ('comment.received','获得评论或回应',2,40)
         on conflict(key) do nothing;`,
      );
      await once(
        'account-level-v2',
        `update users u set account_xp=greatest(u.account_xp,coalesce(
           (select required_xp from account_level_rules r where r.level=u.account_level),0));`,
      );
      await once(
        'account-level-history-v1',
        `insert into account_level_rule_versions(version,max_level,enabled,levels,rules,actor)
         select s.version,s.max_level,s.enabled,
           coalesce((select jsonb_agg(jsonb_build_object('level',r.level,'requiredXp',r.required_xp) order by r.level)
             from account_level_rules r),'[]'::jsonb),
           coalesce((select jsonb_agg(jsonb_build_object('key',x.key,'label',x.label,'xp',x.xp,
             'dailyLimit',x.daily_limit,'enabled',x.enabled) order by x.key)
             from account_xp_rules x),'[]'::jsonb),'system'
         from account_level_settings s where s.singleton=true
         on conflict(version) do nothing;`,
      );
      await once('official-notification-rules-v1', initialNotices);
      if (sandbox)
        await once(
          'demo-base',
          `
      insert into users (id, display_name, avatar_asset, bio, account_level)
      values
        ('demo-user-001', 'YOYO 用户', 'art/face0.webp', '喜欢音乐、游戏和轻松聊天', 12),
        ('momo-001', 'Momo', 'art/face4.webp', '今晚八点见', 18),
        ('night-001', '夜航小队', 'art/face2.webp', '一起开黑和分享新歌', 9),
        ('xiao-man-001', '小满电台', 'art/face7.webp', '晚安电台，慢慢说话', 21)
      on conflict (id) do nothing;
      insert into wallets (user_id, coins)
      select id, case when id = 'demo-user-001' then 120 else 0 end from users
      on conflict (user_id) do nothing;
      insert into direct_messages (id, sender_id, recipient_id, body)
      values
        ('seed-msg-1', 'momo-001', 'demo-user-001', '欢迎回来，今晚八点见'),
        ('seed-msg-2', 'night-001', 'demo-user-001', '今晚开黑吗？'),
        ('seed-msg-3', 'xiao-man-001', 'demo-user-001', '晚安，明天见')
      on conflict (id) do nothing;
    `,
        );
      await once('chat-history', importHistory);
      if (sandbox) await once('demo-social', sampleData);
      await once(
        'space-navigation-v1',
        `alter table operation_settings alter column config set default
           '{"carouselSeconds":7,"about":"","help":"","tabs":["messages","contacts","space"]}';
         update operation_settings set version=version+1,
           config=(config-'seats'-'defaultSeats'-'freeMic') || jsonb_build_object('tabs',
             case when config->'tabs'->>1 in ('space','feed','rooms')
               then '["messages","space","contacts"]'::jsonb
               else '["messages","contacts","space"]'::jsonb end)
           where config ?| array['seats','defaultSeats','freeMic']
              or config->'tabs' ?| array['rooms','feed'];
         update content_revision set revision=revision+1;`,
      );
      await once(
        'archive-channels-v1',
        `update threads set closed_at=now() where kind='channel' and closed_at is null;
         update users set settings=settings-'channels' where settings ? 'channels';`,
      );
      await once(
        'decorations-catalog-v2',
        `alter table user_decoration_items drop constraint if exists user_decoration_items_item_id_check,
           add constraint user_decoration_items_item_id_check check (item_id > 0);`,
      );
      await once(
        'avatar-frame-fixed-layout-v2',
        `update decoration_collections
         set style = jsonb_set(
           (coalesce(style, '{}'::jsonb) - 'opening' - 'avatarScale' - 'frameScale'),
           '{frame}',
           jsonb_build_object(
             'renderVersion', 2,
             'frameId', coalesce(style->'frame'->>'frameId', ''),
             'backgroundAsset', style->'frame'->'backgroundAsset',
             'foregroundAsset', style->'frame'->'foregroundAsset',
             'canvasWidth', 512,
             'canvasHeight', 512,
             'frameScale', 1,
             'frameOffsetX', 0,
             'frameOffsetY', 0,
             'avatarShape', coalesce(style->'frame'->>'avatarShape', 'circle'),
             'animationType', case when exists(
               select 1 from decoration_assets a where a.mime='image/gif'
                 and a.id::text in (frame_asset::text, style->'frame'->>'backgroundAsset',
                                    style->'frame'->>'foregroundAsset')
             ) then 'animated' else coalesce(style->'frame'->>'animationType', 'static') end
           ),
           true
         ), updated_at=now(), version=version+1
         where style->'frame'->>'renderVersion' is distinct from '2';
         update content_revision set revision=revision+1;`,
      );
      await once(
        'decorations-reset-v1',
        `update users set profile=jsonb_set(jsonb_set(profile,'{frame}','0'::jsonb,true),'{bubble}','0'::jsonb,true)`,
      );
      await tx.query(
        'insert into operation_settings(singleton,signup_points) values(true,$1) on conflict do nothing',
        [sandbox ? 120 : 0],
      );
      const firstContent = await tx.query(
        "insert into app_migrations(name) values('operated-content-v2') on conflict do nothing returning name",
      );
      if (firstContent.rowCount) await seedContent(tx);
      await importSeedFiles(tx);
      await once(
        'preserve-message-art-v1',
        `update messages m set extra=coalesce(m.extra,'{}'::jsonb)||jsonb_build_object('asset',i.asset)
          from content_items i where m.kind='sticker' and i.kind='sticker' and m.body=i.id::text
            and m.extra->>'asset' is null and i.asset is not null;`,
      );
      await once(
        'official-account-v1',
        `
        insert into users(id,display_name,avatar_asset,bio,account_level,official,status)
        values('official-yoyo','YOYO 官方','art/mascot.webp','YOYO 官方账号，发布版本更新、活动和重要通知。',99,true,'在线')
        on conflict(id) do update set display_name=excluded.display_name,avatar_asset=excluded.avatar_asset,
          bio=excluded.bio,official=true,official_type='service',status='在线';
        insert into wallets(user_id,coins) values('official-yoyo',0) on conflict(user_id) do nothing;
        insert into threads(id,kind,title,avatar,service)
        select chat_key('official-yoyo',u.id),'direct','YOYO 官方','art/mascot.webp',true
        from users u where u.id<>'official-yoyo'
        on conflict(id) do update set title=excluded.title,avatar=excluded.avatar,service=true;
        insert into participants(chat,member)
        select chat_key('official-yoyo',u.id),'official-yoyo' from users u where u.id<>'official-yoyo'
        on conflict(chat,member) do nothing;
        insert into participants(chat,member)
        select chat_key('official-yoyo',u.id),u.id from users u where u.id<>'official-yoyo'
        on conflict(chat,member) do nothing;
        insert into messages(id,chat,sender,kind,body,extra,client_id)
        select 'official-welcome-1',chat_key('official-yoyo',u.id),'official-yoyo','text',
          '欢迎来到 YOYO。这里会发布版本更新、活动和重要通知。',
          '{"official":true,"title":"YOYO 官方通知"}'::jsonb,'official-welcome-1'
        from users u where u.id='demo-user-001'
        on conflict(id) do nothing;
        `,
      );
      await once(
        'official-service-accounts-v1',
        `update users set official_type='service' where official;
         update threads set service=true where kind='direct' and exists(
           select 1 from participants p join users u on u.id=p.member
           where p.chat=threads.id and u.official
         );`,
      );
    });
  }
}
