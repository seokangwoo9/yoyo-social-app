// User input is bound by the caller. The clauses below are source constants.
export const messageFields = `m.id,m.chat,m.seq::int,m.sender as "senderId",m.sent_at as "createdAt",
 person($1,u) as sender,a.saved,a.reaction,p.nickname,
 m.recalled_at is not null as recalled,
 case when m.recalled_at is null then m.kind else 'recalled' end as kind,
 case when m.recalled_at is null then m.body else '' end as body,
 case when m.recalled_at is null then m.extra else '{}' end as extra,
 case when m.recalled_at is null and f.id is not null then
 jsonb_build_object('id',f.id,'name',f.name,'bytes',f.bytes,'mime',f.mime,'kind',f.kind) end as media,
 case when m.recalled_at is null and q.id is not null and q.seq>me.cleared and not exists(
  select 1 from message_actions qa where qa.member=$1 and qa.message=q.id and qa.deleted)
 then jsonb_build_object('id',q.id,'seq',q.seq,'title',qu.display_name,'body',preview(q)) end as quote,
 case when m.recalled_at is null then (
 select jsonb_agg(jsonb_build_object('emoji',reaction,'title',ru.display_name,'id',ru.id)) from message_actions ra
 join users ru on ru.id=ra.member where ra.message=m.id and ra.reaction<>'' and not blocked($1,ra.member)
 ) end as reactions,
 case when m.kind='poll' and m.recalled_at is null then (
 select jsonb_agg(jsonb_build_object('choice',v.choice,'mine',v.member=$1)) from votes v where v.message=m.id
 ) end as votes`;
export const messageSource = `from messages m join threads t on t.id=m.chat and t.closed_at is null
 join participants me on me.chat=m.chat and me.member=$1
 join users u on u.id=m.sender left join participants p on p.chat=m.chat and p.member=m.sender
 left join uploads f on f.id=m.media left join messages q on q.id=m.quoted
 left join users qu on qu.id=q.sender left join message_actions a on a.message=m.id and a.member=$1`;
export const visibleMessage =
  'm.seq>me.cleared and not coalesce(a.deleted,false)';
