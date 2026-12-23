export const sampleData = `
insert into users(id,display_name,avatar_asset,bio,account_level) values
 ('lin-002','林小夏','art/face1.webp','晴天就要去散步',15),
 ('cheng-003','阿澈','art/face3.webp','路上见',26),
 ('tang-004','小唐同学','art/face5.webp','一起去看海吧',11),
 ('bei-005','北岛','art/face6.webp','喜欢拍照和旅行',16),
 ('moon-006','月白','art/face8.webp','在等一场雪',18)
on conflict do nothing;
insert into wallets(user_id) select id from users on conflict do nothing;
insert into connections(owner,peer,friend,following,label)
select 'demo-user-001',id,true,id='momo-001',case when id in ('lin-002','tang-004') then '同学' else '我的好友' end
from users where id in ('momo-001','night-001','xiao-man-001','lin-002','cheng-003','tang-004','bei-005')
on conflict do nothing;
insert into connections(owner,peer,friend) select peer,owner,true from connections where owner='demo-user-001' and friend on conflict do nothing;
insert into contact_labels(owner,label) values ('demo-user-001','同学') on conflict do nothing;
insert into invitations(sender,recipient,note) values('moon-006','demo-user-001','我是周末摄影群的月白') on conflict do nothing;

insert into threads(id,kind,title,avatar,description,announcement,welcome,access) values
 ('weekend','group','周末去哪儿','art/cover2.webp','有空一起出门走走','周六下午三点，地铁 2 号口见。','欢迎加入，周末一起出发！','approval'),
 ('music','group','一起听歌吧','art/cover1.webp','每天一首好歌','分享你今天的单曲循环','','open'),
 ('photos','group','城市摄影小组','art/cover6.webp','交换拍摄地点和构图技巧','','请先看看相册，分享你的作品。','open'),
 ('campus','group','设计课作业交流','art/cover4.webp','作业与资料共享','','','approval')
on conflict do nothing;
insert into participants(chat,member,role)
select chat,member,case when member=host then 'owner' else 'member' end from
(values ('weekend','demo-user-001',array['demo-user-001','momo-001','lin-002','cheng-003','tang-004','bei-005']),
        ('music','momo-001',array['demo-user-001','momo-001','night-001','xiao-man-001']),
        ('photos','bei-005',array['demo-user-001','bei-005','moon-006','lin-002']),
        ('campus','lin-002',array['demo-user-001','lin-002','tang-004','cheng-003'])) v(chat,host,members),
unnest(v.members) member on conflict do nothing;
insert into threads(id,kind) select chat_key(owner,peer),'direct' from connections where owner='demo-user-001' and friend on conflict do nothing;
insert into participants(chat,member) select chat_key(owner,peer),owner from connections where owner='demo-user-001' or peer='demo-user-001' on conflict do nothing;
insert into messages(chat,sender,body,sent_at)
select chat,sender,body,now()-ago::interval from (values
 ('campus','lin-002','课件我整理好了，明天带过去','3 days'),
 (chat_key('demo-user-001','cheng-003'),'cheng-003','好呀，周末见！','2 days 4 hours'),
 (chat_key('demo-user-001','tang-004'),'tang-004','分享一下你的歌单吧','1 day 11 hours'),
 ('photos','bei-005','这两天的晚霞也太好看了吧','1 day 5 hours'),
 ('music','xiao-man-001','今天想听什么歌？','1 day 3 hours'),
 (chat_key('demo-user-001','bei-005'),'demo-user-001','照片发我一份吧','6 hours'),
 (chat_key('demo-user-001','lin-002'),'lin-002','明天要不要去看展？','98 minutes'),
 (chat_key('demo-user-001','lin-002'),'demo-user-001','好呀，我下午有空','97 minutes'),
 (chat_key('demo-user-001','lin-002'),'lin-002','那门口见 ☀️','96 minutes'),
 ('weekend','demo-user-001','这周还去湖边吗？','38 minutes'),
 ('weekend','lin-002','去！这次我带相机','28 minutes'),
 ('weekend','tang-004','记得带上野餐垫～','24 minutes'),
 (chat_key('demo-user-001','momo-001'),'momo-001','上次说的那首歌我找到了','12 minutes'),
 (chat_key('demo-user-001','momo-001'),'demo-user-001','发我听听！','11 minutes'),
 (chat_key('demo-user-001','momo-001'),'momo-001','好，晚上一起听 🎧','5 minutes')
) v(chat,sender,body,ago) order by ago::interval desc;
update participants p set seen=coalesce((select max(m.seq) from messages m where m.chat=p.chat
 and (m.sender=p.member or m.sent_at<now()-interval '30 minutes')),0)
where member='demo-user-001' and chat in ('campus','music','photos','weekend',chat_key(member,'lin-002'),
  chat_key(member,'cheng-003'),chat_key(member,'bei-005'),chat_key(member,'tang-004'),chat_key(member,'momo-001'));
insert into posts(id,owner,body,visibility,created_at) values
('first-music','xiao-man-001','把今天听到的第一首歌送给你们。今晚八点，电台见。','friends',now()-interval '35 minutes'),
('first-sky','bei-005','周末计划去湖边拍日落，有一起的吗？','public',now()-interval '4 hours');
insert into comments(post,author,body) values ('first-sky','lin-002','算我一个！');
insert into post_actions(member,post,liked) values('momo-001','first-sky',true);
`;
