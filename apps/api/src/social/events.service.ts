import {
  Injectable,
  OnApplicationBootstrap,
  OnModuleDestroy,
} from '@nestjs/common';
import { HttpAdapterHost } from '@nestjs/core';
import type { IncomingMessage, Server } from 'node:http';
import type { Duplex } from 'node:stream';
import { WebSocketServer, WebSocket } from 'ws';
import { AuthService } from '../auth/auth.service';
import { bearer } from '../auth/auth.guard';
import { DatabaseService } from '../database/database.service';

type Link = { id: string; token: string; live: boolean };

/** Sockets only signal changes. Fetching content always requires a fresh access check. */
@Injectable()
export class EventsService implements OnApplicationBootstrap, OnModuleDestroy {
  private readonly sockets = new Map<WebSocket, Link>();
  private readonly ws = new WebSocketServer({
    noServer: true,
    maxPayload: 1024,
  });
  private timer?: NodeJS.Timeout;
  private server?: Server;
  constructor(
    private readonly host: HttpAdapterHost,
    private readonly auth: AuthService,
    private readonly db: DatabaseService,
  ) {}
  onApplicationBootstrap() {
    this.server = this.host.httpAdapter.getHttpServer() as Server;
    this.server.on('upgrade', this.upgrade);
    this.timer = setInterval(
      () => void this.keepAlive().catch(() => {}),
      25000,
    );
    this.timer.unref();
  }
  private readonly upgrade = (
    req: IncomingMessage,
    socket: Duplex,
    head: Buffer,
  ) => {
    if (req.url !== '/api/v1/events') return socket.destroy();
    void this.accept(req, socket, head).catch(() => socket.destroy());
  };
  private async accept(req: IncomingMessage, socket: Duplex, head: Buffer) {
    const token = bearer(req.headers.authorization);
    const { id } = await this.auth.validate(token);
    if (socket.destroyed) return;
    this.ws.handleUpgrade(req, socket, head, (ws) => {
      const link = { id, token, live: true };
      this.sockets.set(ws, link);
      ws.on('pong', () => {
        link.live = true;
      });
      ws.on('close', () => {
        this.sockets.delete(ws);
      });
      ws.on('error', () => ws.terminate());
      let last = 0;
      ws.on('message', (buffer) => {
        if (Date.now() - last < 1200) return;
        last = Date.now();
        try {
          if (!Buffer.isBuffer(buffer)) return;
          const event = JSON.parse(buffer.toString('utf8')) as {
            type?: string;
            chat?: string;
          };
          if (
            event?.type === 'typing' &&
            typeof event.chat === 'string' &&
            event.chat.length < 195
          )
            void this.typing(id, event.chat).catch(() => {});
        } catch {
          ws.close(1007);
        }
      });
      ws.send('{"type":"connected"}');
    });
  }
  private async typing(member: string, chat: string) {
    const other = await this.db.query<{ member: string }>(
      `select peer.member from participants me join participants peer using(chat)
 join threads t on t.id=me.chat where me.chat=$2 and me.member=$1 and t.kind='direct'
 and peer.member<>$1 and not blocked(me.member,peer.member)
 and exists(select 1 from users where id=$1 and coalesce(settings->>'typing','true')='true')`,
      [member, chat],
    );
    this.send(
      other.rows.map((p) => p.member),
      'typing',
      chat,
    );
  }
  private async keepAlive() {
    const list = Array.from(this.sockets.values(), (s) => s.token);
    if (!list.length) return;
    const valid = await this.db.query<{ token: string }>(
      `select s.token from sessions s join users u on u.id=s.user_id
 where token=any($1) and expires_at>now() and u.suspended_at is null`,
      [list],
    );
    const tokens = new Set(valid.rows.map((r) => r.token));
    for (const [socket, s] of this.sockets) {
      if (!tokens.has(s.token)) {
        socket.close(4001, 'expired');
        continue;
      }
      if (!s.live) {
        socket.terminate();
        continue;
      }
      s.live = false;
      socket.ping();
    }
  }
  send(users: Iterable<string>, type = 'sync', id = '') {
    const ids = new Set(users);
    const payload = JSON.stringify({ type, id });
    for (const [ws, s] of this.sockets)
      if (ids.has(s.id) && ws.readyState === WebSocket.OPEN) ws.send(payload);
  }
  contentChanged(source = '') {
    this.send(
      Array.from(this.sockets.values(), (s) => s.id),
      'content',
      source,
    );
  }
  async chat(id: string, type = 'chat') {
    const { rows } = await this.db.query<{ member: string }>(
      'select member from participants where chat=$1',
      [id],
    );
    this.send(
      rows.map((p) => p.member),
      type,
      id,
    );
  }
  async friends(id: string) {
    const { rows } = await this.db.query<{ owner: string }>(
      'select owner from connections where peer=$1 and (friend or following) and not blocked',
      [id],
    );
    this.send([id, ...rows.map((p) => p.owner)]);
  }
  onModuleDestroy() {
    this.server?.off('upgrade', this.upgrade);
    clearInterval(this.timer);
    for (const ws of this.sockets.keys()) ws.terminate();
    this.ws.close();
  }
}
