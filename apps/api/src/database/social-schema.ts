export const socialSchema = `
create table if not exists app_migrations(name text primary key, completed_at timestamptz not null default now());
create sequence if not exists yoyo_numbers start 10001001;
alter table users add column if not exists number bigint default nextval('yoyo_numbers') not null,
  add column if not exists password_hash text,
  add column if not exists official boolean not null default false,
  add column if not exists official_type text not null default 'user',
  add column if not exists official_config jsonb not null default '{}',
  add column if not exists status text not null default '在线',
  add column if not exists profile jsonb not null default '{}',
  add column if not exists settings jsonb not null default '{}',
  add column if not exists last_seen timestamptz,
  add column if not exists suspended_at timestamptz,
  add column if not exists account_xp bigint not null default 0;
create unique index if not exists users_number on users(number);
create unique index if not exists users_unique_account on users(lower(email)) where email is not null;
create table if not exists account_level_settings(
  singleton boolean primary key default true check(singleton),
  max_level integer not null default 100 check(max_level between 1 and 100),
  enabled boolean not null default true,
  version integer not null default 1,
  updated_at timestamptz not null default now()
);
create table if not exists account_level_rules(
  level integer primary key check(level between 1 and 100),
  required_xp bigint not null check(required_xp>=0),
  updated_at timestamptz not null default now()
);
create table if not exists account_xp_rules(
  key text primary key,
  label text not null,
  xp integer not null check(xp>=0),
  daily_limit integer check(daily_limit is null or daily_limit>=0),
  enabled boolean not null default true,
  updated_at timestamptz not null default now()
);
create table if not exists account_xp_events(
  id uuid primary key default gen_random_uuid(),
  event_id text unique not null,
  user_id text not null references users(id) on delete cascade,
  source text not null,
  amount integer not null,
  metadata jsonb not null default '{}',
  actor text not null default 'system',
  created_at timestamptz not null default now()
);
create index if not exists account_xp_events_user_time on account_xp_events(user_id,created_at desc);
create index if not exists account_xp_events_source_time on account_xp_events(user_id,source,created_at desc);
create table if not exists account_level_rule_versions(
  id uuid primary key default gen_random_uuid(),
  version integer not null unique,
  max_level integer not null check(max_level between 1 and 100),
  enabled boolean not null,
  levels jsonb not null,
  rules jsonb not null,
  status text not null default 'published' check(status in ('published','rolled_back')),
  actor text not null default 'system',
  created_at timestamptz not null default now()
);
create index if not exists account_level_rule_versions_time on account_level_rule_versions(created_at desc);
alter table sessions add column if not exists id uuid not null default gen_random_uuid(),
  add column if not exists device text not null default 'YOYO',
  add column if not exists last_used timestamptz not null default now();

create table if not exists connections(
  owner text not null references users(id) on delete cascade,
  peer text not null references users(id) on delete cascade,
  friend boolean not null default false,
  following boolean not null default false,
  blocked boolean not null default false,
  starred boolean not null default false,
  note text not null default '',
  label text not null default '我的好友',
  primary key (owner,peer), check (owner<>peer)
);
create index if not exists connections_by_peer on connections(peer,owner);
create table if not exists contact_labels(
  owner text not null references users(id) on delete cascade,
  label text not null,
  position serial not null,
  primary key(owner,label)
);
create table if not exists invitations(
  id text primary key default gen_random_uuid()::text,
  sender text not null references users(id),
  recipient text not null references users(id),
  note text not null default '',
  state text not null default 'pending',
  created_at timestamptz not null default now(),
  check (sender<>recipient)
);
create unique index if not exists invitations_pending on invitations(least(sender,recipient),greatest(sender,recipient)) where state='pending';

create sequence if not exists group_numbers start 60008001;
create table if not exists threads(
  id text primary key default gen_random_uuid()::text,
  kind text not null check (kind in ('direct','group','self')),
  number bigint unique default nextval('group_numbers'),
  title text not null default '',
  avatar text not null default '',
  announcement text not null default '',
  description text not null default '',
  welcome text not null default '',
  access text not null default 'approval',
  silenced boolean not null default false,
  service boolean not null default false,
  created_at timestamptz not null default now(),
  closed_at timestamptz
);
alter table threads add column if not exists service boolean not null default false;
create table if not exists participants(
  chat text not null references threads(id) on delete cascade,
  member text not null references users(id) on delete cascade,
  role text not null default 'member',
  nickname text not null default '',
  silenced boolean not null default false,
  pinned boolean not null default false,
  muted boolean not null default false,
  marked boolean not null default false,
  seen bigint not null default 0,
  cleared bigint not null default 0,
  hidden bigint not null default -1,
  joined_at timestamptz not null default now(),
  primary key(chat,member)
);
create index if not exists participants_member on participants(member,chat);
-- Highest message sequence this participant has successfully received from the
-- chat history endpoint. Messages remain retained until every participant is
-- past their sequence cursor.
alter table participants add column if not exists delivered bigint not null default 0;
create table if not exists group_requests(
  id text primary key default gen_random_uuid()::text,
  chat text not null references threads(id) on delete cascade,
  applicant text not null references users(id),
  inviter text references users(id),
  note text not null default '',
  state text not null default 'pending',
  created_at timestamptz not null default now()
);
create unique index if not exists group_pending on group_requests(chat,applicant) where state='pending';

create table if not exists uploads(
  id text primary key,
  owner text not null references users(id),
  name text not null,
  kind text not null,
  mime text not null,
  bytes integer not null,
  created_at timestamptz not null default now()
);
create table if not exists messages(
  id text primary key default gen_random_uuid()::text,
  seq bigserial not null unique,
  chat text not null references threads(id) on delete cascade,
  sender text not null references users(id),
  kind text not null default 'text',
  body text not null,
  media text references uploads(id),
  extra jsonb not null default '{}',
  quoted text references messages(id) on delete set null,
  client_id text,
  sent_at timestamptz not null default clock_timestamp(),
  recalled_at timestamptz,
  unique(sender,chat,client_id)
);
create index if not exists messages_by_chat on messages(chat,seq desc);
create index if not exists messages_by_media on messages(media) where media is not null;
create table if not exists message_actions(
  member text not null references users(id) on delete cascade,
  message text not null references messages(id) on delete cascade,
  deleted boolean not null default false,
  saved boolean not null default false,
  reaction text not null default '',
  primary key(member,message)
);
create table if not exists votes(
  message text not null references messages(id) on delete cascade,
  member text not null references users(id),
  choice integer not null,
  primary key(message,member)
);
create table if not exists posts(
  id text primary key default gen_random_uuid()::text,
  owner text not null references users(id),
  body text not null default '',
  media text[] not null default '{}',
  album text not null default '',
  visibility text not null default 'friends',
  shared text references posts(id) on delete set null,
  client_id text,
  created_at timestamptz not null default now(),
  unique(owner,client_id)
);
create index if not exists posts_time on posts(created_at desc);
create table if not exists stories(
  id text primary key default gen_random_uuid()::text,
  owner text not null references users(id) on delete cascade,
  media text not null references uploads(id) on delete cascade,
  caption text not null default '',
  visibility text not null default 'friends',
  client_id text,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  unique(owner,client_id)
);
create index if not exists stories_expiry on stories(expires_at desc);
create index if not exists stories_media on stories(media);
alter table stories add column if not exists effect text not null default 'original',
  add column if not exists muted boolean not null default false;
create table if not exists story_views(
  story text not null references stories(id) on delete cascade,
  viewer text not null references users(id) on delete cascade,
  viewed_at timestamptz not null default now(),
  primary key(story,viewer)
);
alter table story_views add column if not exists liked boolean not null default false;
create index if not exists story_views_by_viewer on story_views(viewer,story);
create table if not exists comments(
  id text primary key default gen_random_uuid()::text,
  post text not null references posts(id) on delete cascade,
  author text not null references users(id),
  reply_to text references comments(id) on delete set null,
  body text not null,
  created_at timestamptz not null default now()
);
create index if not exists comments_by_post on comments(post,created_at);
create table if not exists post_actions(
  member text not null references users(id) on delete cascade,
  post text not null references posts(id) on delete cascade,
  liked boolean not null default false,
  reaction text not null default '',
  saved boolean not null default false,
  primary key(member,post)
);
alter table post_actions add column if not exists reaction text not null default '';
create table if not exists events(
  id text primary key default gen_random_uuid()::text,
  recipient text not null references users(id) on delete cascade,
  actor text references users(id),
  kind text not null,
  target text not null,
  body text not null,
  seen boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists events_by_recipient on events(recipient,created_at desc);
create table if not exists admin_roles(
  id uuid primary key default gen_random_uuid(),
  name text not null,
  scopes text[] not null,
  version integer not null default 1
);
create unique index if not exists admin_role_name on admin_roles(lower(name));
create table if not exists admin_assignments(
  member text primary key references users(id) on delete cascade,
  role uuid not null references admin_roles(id) on delete restrict,
  assigned_at timestamptz not null default now()
);
create table if not exists admin_changes(
 seq bigserial primary key,
 action text not null, target text not null, actor text not null default 'local-admin',
 payload jsonb not null default '{}',
 created_at timestamptz not null default now()
);
create index if not exists admin_by_target on admin_changes(target,seq desc);
create table if not exists reports(
  id text primary key default gen_random_uuid()::text,
  author text not null references users(id),
  kind text not null,
  target text not null,
  body text not null,
  state text not null default 'pending',
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);
alter table reports add column if not exists resolved_at timestamptz;
create table if not exists calls(
  id text primary key default gen_random_uuid()::text,
  chat text not null references threads(id) on delete cascade,
  caller text not null references users(id),
  mode text not null,
  state text not null default 'ringing',
  started_at timestamptz not null default now(),
  answered_at timestamptz,
  ended_at timestamptz
);
create unique index if not exists single_call on calls(chat) where ended_at is null;
create table if not exists call_members(
  call text not null references calls(id) on delete cascade,
  member text not null references users(id),
  state text not null default 'invited',
  touched timestamptz not null default now(),
  primary key(call,member)
);
create table if not exists user_decoration_items(
  member text not null references users(id) on delete cascade,
  kind text not null check (kind in ('frame','bubble')),
  item_id integer not null check (item_id > 0),
  permanent boolean not null default false,
  expires_at timestamptz,
  purchased_at timestamptz not null default now(),
  primary key(member,kind,item_id)
);
create unique index if not exists decoration_retry on ledger_entries(user_id,(metadata->>'clientId')) where kind='decoration';
create table if not exists decoration_assets(
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('frame','bubble','banner','wall','carousel','preview')),
  storage_key text not null unique,
  mime text not null,
  bytes integer not null check (bytes > 0),
  created_at timestamptz not null default now()
);
create index if not exists decoration_assets_kind on decoration_assets(kind,created_at desc);
create sequence if not exists decoration_collection_ids start 6;
create table if not exists decoration_collections(
  id integer primary key default nextval('decoration_collection_ids'),
  title text not null,
  slogan text not null default '',
  tags text not null default '',
  status text not null default 'draft' check (status in ('draft','published','archived')),
  featured boolean not null default false,
  featured_rank integer not null default 0,
  carousel_enabled boolean not null default true,
  carousel_cta text not null default '立即试穿',
  carousel_asset uuid references decoration_assets(id) on delete set null,
  frame_asset uuid references decoration_assets(id) on delete set null,
  bubble_asset uuid references decoration_assets(id) on delete set null,
  banner_asset uuid references decoration_assets(id) on delete set null,
  wall_asset uuid references decoration_assets(id) on delete set null,
  frame_monthly_price integer not null default 12,
  frame_permanent_price integer not null default 80,
  bubble_monthly_price integer not null default 10,
  bubble_permanent_price integer not null default 60,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists decoration_collections_store on decoration_collections(status,featured,featured_rank,id);
alter table decoration_assets drop constraint if exists decoration_assets_kind_check;
alter table decoration_assets add column if not exists released_at timestamptz, add column if not exists width int, add column if not exists height int;
alter table decoration_collections add column if not exists style jsonb not null default '{}',
  add column if not exists carousel_rank int not null default 0,
  add column if not exists version integer not null default 1,
  add column if not exists released boolean not null default false;
create sequence if not exists content_ids start 100;
alter table decoration_collections add column if not exists background_id integer;
alter table decoration_collections alter column background_id set default nextval('content_ids');
create unique index if not exists collection_background on decoration_collections(background_id);
create table if not exists content_items(
  kind text not null,
  id integer not null default nextval('content_ids'),
  code text not null unique,
  title text not null,
  asset uuid references decoration_assets(id),
  price integer check(price > 0),
  rank integer not null default 0,
  status text not null check(status in ('draft','published','archived')),
  released boolean not null default false,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  primary key (kind,id)
);
create index if not exists content_by_kind on content_items(kind,status,rank,id);
create table if not exists operation_settings(
  singleton boolean primary key check(singleton),
  version int not null default 1,
  signup_points int not null default 0,
  config jsonb not null default '{"carouselSeconds":7,"about":"","help":"","tabs":["messages","contacts","space"]}'
);
create table if not exists content_revision(
  singleton boolean primary key check(singleton), revision bigint not null default 1);
insert into content_revision(singleton) values(true) on conflict do nothing;
create table if not exists decoration_favorites(
  member text not null references users(id) on delete cascade,
  kind text not null check (kind in ('frame','bubble','set')),
  item_id integer not null check (item_id > 0),
  created_at timestamptz not null default now(),
  primary key(member,kind,item_id)
);
create table if not exists profile_likes(
  owner text not null references users(id),
  visitor text not null references users(id),
  day date not null default current_date,
  total integer not null default 1,
  primary key(owner,visitor,day)
);

create or replace function blocked(a text,b text) returns boolean language sql stable as $$
  select exists (select 1 from connections c where c.blocked and ((c.owner=a and c.peer=b) or (c.owner=b and c.peer=a)))
$$;
create or replace function may_view_story(viewer text,s stories) returns boolean language sql stable as $$
  select s.expires_at>now() and not blocked(viewer,s.owner)
   and exists(select 1 from users u where u.id=s.owner and u.suspended_at is null)
   and (s.owner=viewer or s.visibility='public' or
    (s.visibility='friends' and exists(
      select 1 from connections c where c.owner=s.owner and c.peer=viewer and c.friend and not c.blocked)))
$$;
create or replace function may_read(viewer text,p posts) returns boolean language sql stable as $$
  select viewer=p.owner or (not blocked(viewer,p.owner) and
    exists(select 1 from users u where u.id=p.owner and u.suspended_at is null) and
    (p.visibility='public' or (p.visibility='friends' and exists(
      select 1 from connections c where c.owner=p.owner and c.peer=viewer and c.friend))))
$$;
-- Resolve the current selection at read time, including for other users and message history.
create or replace function active_profile(u users) returns jsonb language sql stable as $$
  select u.profile || jsonb_build_object(
    'frame',coalesce(max(i.item_id) filter (where i.kind='frame'),0),
    'bubble',coalesce(max(i.item_id) filter (where i.kind='bubble'),0))
  from user_decoration_items i
  where i.member=u.id and (i.permanent or i.expires_at>now())
    and i.item_id::text = (u.profile->>i.kind)
$$;
create or replace function person(viewer text,u users) returns jsonb language sql stable as $$
 select jsonb_build_object(
   'id',u.id,'number',u.number::text,'displayName',u.display_name,'avatarAsset',u.avatar_asset,'official',u.official,
   'officialType',case when u.official then coalesce(nullif(u.official_type,''),'service') end,
   'title',case when u.official then u.display_name else coalesce(nullif(c.note,''),u.display_name) end,'note',coalesce(c.note,''),'bio',u.bio,
   'accountLevel',case when viewer=u.id or u.profile->>'hideLevel' is distinct from 'true' then u.account_level end,
   'profile',active_profile(u),'status',case when u.official then '在线' when viewer=u.id then u.status
     when u.status='隐身' or u.last_seen is null or u.last_seen<now()-interval '65 seconds'
       or coalesce(u.settings->>'showStatus','true')='false' or not coalesce(c.friend,false) then '离线'
     else u.status end,
   'blocked',coalesce(c.blocked,false),'friend',coalesce(c.friend,false),
   'following',coalesce(c.following,false),'starred',coalesce(c.starred,false),
   'label',coalesce(c.label,'我的好友'),
   'likes',coalesce((select sum(total) from profile_likes where owner=u.id),0)
 )
 from (select 1) dummy left join connections c on c.owner=viewer and c.peer=u.id
$$;
create or replace function chat_key(a text,b text) returns text language sql immutable as $$
 select case when a=b then 'self:'||a else 'dm:'||least(a collate "C",b)||':'||greatest(a collate "C",b) end
$$;
create or replace function preview(m messages) returns text language sql stable as $$
 select case when m.recalled_at is not null then '撤回了一条消息' else case m.kind
 when 'image' then '[图片]' when 'video' then '[视频]' when 'audio' then '[语音]'
 when 'file' then '[文件] '||m.body when 'room' then '[邀请已失效]'
 when 'profile' then '[个人名片] '||m.body when 'poll' then '[投票] '||m.body
 when 'story' then '[回复限时动态] '||m.body
 when 'post' then '[分享] '||m.body when 'sticker' then '[表情]' else m.body end end
$$;
`;
