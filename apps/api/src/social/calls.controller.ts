import {
  BadRequestException,
  Body,
  ConflictException,
  Controller,
  ForbiddenException,
  OnModuleDestroy,
  OnModuleInit,
  Param,
  Post,
  ServiceUnavailableException,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { Actor, AuthGuard } from '../auth/auth.guard';
import { FeatureFlagsService } from '../feature-flags/feature-flags.service';
import { one, parse, userKey, type Sql } from '../common';
import { EventsService } from './events.service';
import { maySend, membership } from './chat-policy';
import { RtcService } from './rtc.service';

type Call = {
  id: string;
  chat: string;
  caller: string;
  mode: 'audio' | 'video';
  state: string;
  answered_at: Date | null;
  started_at: Date;
};

@Controller()
@UseGuards(AuthGuard)
export class CallsController implements OnModuleInit, OnModuleDestroy {
  private timer?: NodeJS.Timeout;
  constructor(
    private db: DatabaseService,
    private flags: FeatureFlagsService,
    private events: EventsService,
    private rtc: RtcService,
  ) {}
  onModuleInit() {
    this.timer = setInterval(() => void this.expire().catch(() => {}), 12000);
    this.timer.unref();
  }
  onModuleDestroy() {
    clearInterval(this.timer);
  }

  private async finish(tx: Sql, c: Call, reason: string) {
    const seconds = c.answered_at
      ? Math.max(1, Math.floor((Date.now() - c.answered_at.getTime()) / 1000))
      : 0;
    const title = c.mode === 'audio' ? '语音通话' : '视频通话';
    const caption = seconds
      ? '通话时长 ' +
        Math.floor(seconds / 60)
          .toString()
          .padStart(2, '0') +
        ':' +
        (seconds % 60).toString().padStart(2, '0')
      : reason;
    await tx.query(
      "update calls set state='ended',ended_at=now() where id=$1",
      [c.id],
    );
    await tx.query(
      `insert into messages(chat,sender,kind,body,extra) values($1,$2,'call',$3,$4)`,
      [c.chat, c.caller, title + ' · ' + caption, { mode: c.mode, seconds }],
    );
  }

  private async expire() {
    const result = await this.db.transaction(async (tx) => {
      await tx.query(`update call_members m set state='left' from calls c where m.call=c.id and c.ended_at is null and (
 (m.state='joined' and m.touched<now()-interval '70 seconds') or
 (m.state='invited' and c.started_at<now()-interval '60 seconds'))`);
      const expired =
        await tx.query<Call>(`select * from calls c where c.ended_at is null and
 ((select count(*) from call_members cm where cm.call=c.id and cm.state in('joined','invited'))<2 or
 not exists(select 1 from call_members cm where cm.call=c.id and cm.state='joined') or
 exists(select 1 from threads where id=c.chat and closed_at is not null))
 for update skip locked`);
      for (const call of expired.rows) await this.finish(tx, call, '未接听');
      return expired.rows;
    });
    for (const c of result) {
      await this.events.chat(c.chat, 'call');
      await this.rtc.moderate('call-' + c.id, 'close');
    }
  }

  @Post('chats/:chat/call')
  async start(
    @Actor() id: string,
    @Param('chat') chat: string,
    @Body() raw: unknown,
  ) {
    const b = parse(
      z.object({
        mode: z.enum(['audio', 'video']),
        members: z.array(userKey).min(1).max(15).optional(),
      }),
      raw,
    );
    this.flags.require('social.chat.calls', id);
    if (!this.rtc.ready && process.env.NODE_ENV !== 'test')
      throw new ServiceUnavailableException('通话服务尚未配置');
    await this.expire();
    const key = await this.db.transaction(async (tx) => {
      const m = await maySend(tx, this.flags, id, chat);
      if (m.kind !== 'direct' && m.kind !== 'group')
        throw new BadRequestException('仅支持好友和群聊通话');
      if (m.kind === 'group' && !b.members)
        throw new BadRequestException('请选择参与通话的群成员');
      const invite =
        m.kind === 'group'
          ? Array.from(new Set([id, ...(b.members ?? [])]))
          : null;
      const members = await tx.query<{ member: string }>(
        `select p.member from participants p join users u on u.id=p.member
 where p.chat=$1 and not blocked($2,p.member) and ($3::text[] is null or p.member=any($3))
 and not exists(select 1 from call_members a join calls c on c.id=a.call
 where a.member=p.member and a.state in('joined','invited') and c.ended_at is null) order by u.id for update of u`,
        [chat, id, invite],
      );
      const targets = members.rows
        .map((row) => row.member)
        .filter(
          (peer) => this.flags.evaluate('social.chat.calls', peer).enabled,
        );
      if (
        targets.length < 2 ||
        !targets.includes(id) ||
        (invite && targets.length !== invite.length)
      )
        throw new ConflictException('成员忙线中或无法接听');
      const call = await one(
        tx,
        `insert into calls(chat,caller,mode) values($1,$2,$3) on conflict do nothing returning id`,
        [chat, id, b.mode],
        '当前会话已有通话',
      );
      await tx.query(
        `insert into call_members(call,member,state)
 select $1,peer,case when peer=$2 then 'joined' else 'invited' end from unnest($3::text[]) peer`,
        [call.id, id, targets],
      );
      return call.id;
    });
    await this.events.chat(chat, 'call');
    return { id: key };
  }

  @Post('calls/:key/action')
  async update(
    @Actor() id: string,
    @Param('key') key: string,
    @Body() raw: unknown,
  ) {
    const { action } = parse(
      z.object({ action: z.enum(['accept', 'decline', 'end', 'heartbeat']) }),
      raw,
    );
    const result = await this.db.transaction(async (tx) => {
      const c = await one<Call & { member_state: string }>(
        tx,
        `select c.*,m.state as member_state from calls c join call_members m on c.id=m.call
 where c.id=$1 and c.ended_at is null and m.member=$2 and m.state in('invited','joined') for update of c,m`,
        [key, id],
        '通话已结束',
      );
      await membership(tx, id, c.chat);
      if (action === 'accept' || action === 'heartbeat') {
        this.flags.require('social.chat.calls', id);
        if (
          c.member_state === 'invited' &&
          (action === 'heartbeat' ||
            Date.now() - c.started_at.getTime() > 60000)
        )
          throw new ForbiddenException('呼叫已失效');
        if (action === 'accept' && c.caller !== id)
          await tx.query(
            "update calls set state='active',answered_at=coalesce(answered_at,now()) where id=$1",
            [key],
          );
        await tx.query(
          "update call_members set state='joined',touched=now() where call=$1 and member=$2",
          [key, id],
        );
        return { chat: c.chat, ended: false };
      }
      await tx.query(
        "update call_members set state='left' where call=$1 and member=$2",
        [key, id],
      );
      const active = await tx.query(
        "select 1 from call_members where call=$1 and state in ('joined','invited')",
        [key],
      );
      const end =
        active.rows.length < 2 || (id === c.caller && c.state === 'ringing');
      if (end)
        await this.finish(tx, c, action === 'decline' ? '已拒绝' : '已取消');
      return { chat: c.chat, ended: end };
    });
    if (action !== 'heartbeat') await this.events.chat(result.chat, 'call');
    if (result.ended) await this.rtc.moderate('call-' + key, 'close');
    else if (action === 'end' || action === 'decline')
      await this.rtc.moderate('call-' + key, 'remove', id);
    return result;
  }

  @Post('calls/:key/token')
  async token(@Actor() id: string, @Param('key') key: string) {
    this.flags.require('social.chat.calls', id);
    const c = await one<Call>(
      this.db,
      `select c.* from calls c join call_members m on c.id=m.call where c.id=$1 and
 c.ended_at is null and m.member=$2 and m.state='joined' and m.touched>now()-interval '70 seconds' and not blocked(c.caller,$2)`,
      [key, id],
      '通话已结束',
    );
    await membership(this.db, id, c.chat);
    return this.rtc.token(id, 'call-' + key, true, c.mode === 'video');
  }
}
