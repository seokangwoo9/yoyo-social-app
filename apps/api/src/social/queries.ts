export const threadsSql = `
select t.id,t.kind,t.number::text,t.announcement,t.description,t.access,t.welcome,t.silenced,t.service,
  case when t.kind='direct' then case when u.official then u.display_name else coalesce(nullif(c.note,''),u.display_name) end when t.kind='self' then '我的电脑' else t.title end as title,
  case when t.kind='direct' then u.avatar_asset else t.avatar end as "avatarAsset",
  u.id as "peerId",coalesce(u.official,false) as official,case when t.kind='direct' then active_profile(u) end as profile,
  p.role,p.muted,p.pinned,p.nickname,p.marked,p.seen::int,
  p.silenced as "noTalk",p.hidden>=coalesce(m.seq,0) as hidden,
  (select count(*)::int from participants a where a.chat=t.id) as count,
  case when t.kind='direct' and coalesce(u.settings->>'readReceipts','true')='true' and not blocked($1,u.id)
   then other.seen::int end as "peerSeen",
  m.sent_at as time,coalesce(m.seq,0)::int as seq,
  case when m.id is null then '' else concat(
    case when t.kind='group' and m.sender<>$1 and m.kind<>'system' and m.recalled_at is null
      then coalesce(nullif(author.nickname,''),sender.display_name,'')||'：' else '' end,preview(m)) end as preview,
  greatest(p.marked::int,unread.total) as unread,coalesce(unread.mentioned,false) as mentioned
from participants p join threads t on p.chat=t.id
left join participants other on other.chat=t.id and t.kind='direct' and other.member<>$1
left join users u on u.id=other.member
left join connections c on c.owner=$1 and c.peer=u.id
left join lateral (
  select msg.* from messages msg where msg.chat=p.chat and msg.seq>p.cleared and not exists(
    select 1 from message_actions a where a.message=msg.id and a.member=$1 and a.deleted
  ) order by msg.seq desc limit 1
) m on true
left join users sender on sender.id=m.sender
left join participants author on author.member=m.sender and author.chat=m.chat
left join lateral (
 select count(*)::int as total,bool_or((msg.extra->'mentions') ? $1 or (msg.extra->'mentions') ? 'all') as mentioned
 from messages msg where msg.chat=t.id and msg.seq>greatest(p.seen,p.cleared)
 and msg.sender<>$1 and msg.recalled_at is null and msg.kind<>'system'
 and not exists(select 1 from message_actions a where a.message=msg.id and a.member=$1 and a.deleted)
) unread on true
where p.member=$1 and t.closed_at is null and t.kind<>'channel' and (not t.service or u.suspended_at is null)
order by p.pinned desc,coalesce(m.sent_at,t.created_at) desc,t.id limit 1000`;

export const callSql = `select c.id,c.chat,c.mode,c.caller,c.state,c.started_at as "startedAt",c.answered_at as "answeredAt",
 a.state as "myState",person($1,u) as initiator,t.kind,t.title,
 (select jsonb_agg(jsonb_build_object('id',member,'state',state)) from call_members cm where cm.call=c.id) as members
 from calls c join call_members a on a.call=c.id join threads t on t.id=c.chat
 join users u on u.id=c.caller join participants p on p.chat=t.id and p.member=$1
 where a.member=$1 and a.state in ('invited','joined') and c.ended_at is null
 and t.closed_at is null and not blocked(c.caller,$1)
 and (c.state<>'ringing' or c.started_at>now()-interval '60 seconds')
 and (a.state<>'invited' or c.started_at>now()-interval '60 seconds')
 and exists(select 1 from call_members m where m.call=c.id and m.state='joined' and m.touched>now()-interval '70 seconds')
 order by c.started_at desc limit 5`;

export const storiesSql = `select s.id,s.caption,s.created_at as time,s.expires_at as expires,s.media,
 s.owner=$1 as mine, v.story is not null as viewed,coalesce(v.liked,false) as liked,
 case when s.owner=$1 then (select count(*)::int from story_views a where a.story=s.id and not blocked($1,a.viewer)) end as "viewCount",
 s.visibility,s.effect,s.muted,person($1,u) as person,f.kind as "mediaKind"
 from stories s join users u on u.id=s.owner join uploads f on f.id=s.media
 left join story_views v on v.story=s.id and v.viewer=$1
 where s.expires_at>now() and may_view_story($1,s)
 order by (s.owner=$1) desc,s.created_at desc limit 500`;
