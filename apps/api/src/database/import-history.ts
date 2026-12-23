export const importHistory = `
insert into threads(id,kind,created_at)
 select chat_key(sender_id,recipient_id),case when sender_id=recipient_id then 'self' else 'direct' end,min(created_at)
 from direct_messages group by 1,2 on conflict do nothing;
insert into participants(chat,member)
 select chat_key(sender_id,recipient_id),sender_id from direct_messages
 union select chat_key(sender_id,recipient_id),recipient_id from direct_messages on conflict do nothing;
insert into messages(id,chat,sender,body,sent_at)
 select id,chat_key(sender_id,recipient_id),sender_id,body,created_at from direct_messages order by created_at,id on conflict do nothing;
update participants p set seen=coalesce((select max(m.seq) from messages m join direct_messages d on d.id=m.id
 where m.chat=p.chat and (m.sender=p.member or d.read_at is not null)),0);
`;
