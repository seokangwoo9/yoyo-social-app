// Private notification attachments never become public catalog assets.
export const noticeSchema = `
create table if not exists notice_images (
 id uuid primary key, storage_key text unique not null, mime text not null,
 bytes integer not null, width integer not null, height integer not null,
 actor text not null, created_at timestamptz not null default now()
);
create table if not exists notice_event_types (
 key text primary key, name text not null, fields jsonb not null, builtin boolean not null default false,
 created_at timestamptz not null default now()
);
create table if not exists notice_templates (
 id uuid primary key default gen_random_uuid(), name text not null, event text not null references notice_event_types(key),
 mode text not null check(mode in ('all','any')), conditions jsonb not null default '[]',
 title text not null, body text not null, image uuid references notice_images(id),
 enabled boolean not null default false, version integer not null default 1,
 actor text not null, updated_at timestamptz not null default now()
);
create index if not exists notice_active on notice_templates(event) where enabled;
create table if not exists notice_runs (
 event text not null, source text not null, recipient text not null references users(id) on delete cascade,
 created_at timestamptz not null default now(), primary key(event, source, recipient)
);
create table if not exists notice_batches (
 id uuid primary key, actor text not null, recipient text references users(id),
 official_id text references users(id),
 event text, template uuid, template_name text,
 title text not null, body text not null, image uuid references notice_images(id),
 recipients integer not null default 0, created_at timestamptz not null default clock_timestamp()
);
create index if not exists notice_batch_time on notice_batches(created_at desc);
create index if not exists notice_batch_target on notice_batches(recipient,created_at desc);
create index if not exists notice_batch_image on notice_batches(image,recipient) where image is not null;
create index if not exists notice_batch_template on notice_batches(template) where template is not null;
alter table notice_batches add column if not exists official_id text references users(id);
create index if not exists notice_batch_official_time on notice_batches(official_id,created_at desc);
create index if not exists user_registration_order on users(created_at desc,id) where not official;
`;

export const initialNotices = `
insert into notice_event_types (key,name,fields,builtin) values
 ('wallet.adjusted','管理员调整钻石','[{"key":"amount","name":"变动数量（有正负）","type":"number"},{"key":"quantity","name":"变动数量（绝对值）","type":"number"}]',true),
 ('user.registered','用户注册','[{"key":"amount","name":"注册赠送数量","type":"number"}]',true),
 ('decoration.purchased','购买装扮','[{"key":"amount","name":"消费数量","type":"number"},{"key":"item","name":"装扮名称","type":"text"},{"key":"plan","name":"购买期限","type":"text"}]',true),
 ('gift.sent','送出礼物','[{"key":"amount","name":"礼物价值","type":"number"},{"key":"gift","name":"礼物名称","type":"text"},{"key":"receiver","name":"接收人昵称","type":"text"}]',true),
 ('gift.received','收到礼物','[{"key":"amount","name":"礼物价值","type":"number"},{"key":"gift","name":"礼物名称","type":"text"},{"key":"sender","name":"赠送人昵称","type":"text"}]',true),
 ('account.level_up','账号等级提升','[{"key":"previous","name":"原等级","type":"number"},{"key":"level","name":"新等级","type":"number"}]',true),
 ('wallet.recharged','充值成功','[{"key":"amount","name":"到账数量","type":"number"}]',true)
 on conflict do nothing;
insert into notice_templates(name,event,mode,conditions,title,body,enabled,actor)
 values ('钻石到账提醒','wallet.adjusted','all','[{"field":"amount","op":"gt","value":0}]',
 '钻石到账','{{name}}，你收到了 {{quantity}} 钻石，当前余额为 {{balance}} 钻石。',true,'system'),
 ('钻石扣减提醒','wallet.adjusted','all','[{"field":"amount","op":"lt","value":0}]',
 '钻石余额变动','本次扣减 {{quantity}} 钻石，当前余额为 {{balance}} 钻石。',true,'system');
`;
