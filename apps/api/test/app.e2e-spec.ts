import { WebSocket } from 'ws';
import { Test } from '@nestjs/testing';
import type { INestApplication } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { rm } from 'node:fs/promises';
import { resolve, dirname } from 'node:path';
import { Pool } from 'pg';
import request from 'supertest';
import type { App } from 'supertest/types';
import { z } from 'zod';
import { AppModule } from '../src/app.module';

// Validate only the fields each scenario reads. Other fields remain available to Jest matchers.
const row = z.looseObject({});
const key = z.looseObject({ id: z.string() });
const result = {
  auth: z.looseObject({ token: z.string(), user: key }),
  status: z.looseObject({ status: z.string() }),
  token: z.looseObject({ token: z.string() }),
  account: z.looseObject({
    me: z.looseObject({
      number: z.string().optional(),
      displayName: z.string().optional(),
      accountLevel: z.number().optional(),
      profile: z.looseObject({ frame: z.number() }).optional(),
    }),
  }),
  snapshot: z.looseObject({
    me: row,
    flags: z.record(z.string(), z.boolean()),
  }),
  users: z.looseObject({ users: z.array(row) }),
  officialAccounts: z.looseObject({ officialAccounts: z.array(row) }),
  conversations: z.looseObject({
    conversations: z.array(
      z.looseObject({
        id: z.string(),
        peerId: z.string().nullish(),
        unread: z.number(),
        hidden: z.boolean().optional(),
      }),
    ),
  }),
  recipients: z.looseObject({ recipients: z.number() }),
  id: key,
  numeric: z.looseObject({ id: z.number().int() }),
  seq: z.looseObject({ seq: z.number() }),
  more: z.looseObject({ more: z.boolean() }),
  name: z.looseObject({ name: z.string() }),
  data: z.looseObject({
    data: z.array(
      z.looseObject({
        id: z.string().optional(),
        seq: z.number().optional(),
        body: z.string().nullish(),
        senderId: z.string().optional(),
        kind: z.string().optional(),
        quote: z.looseObject({ body: z.string().nullish() }).nullish(),
        votes: z.array(z.looseObject({ choice: z.number() })).nullish(),
        reactions: z.array(z.looseObject({ emoji: z.string() })).nullish(),
      }),
    ),
  }),
  post: z.looseObject({
    data: z.array(
      z.looseObject({
        media: z.array(key),
        likes: z.array(key),
        comments: z.array(key.extend({ body: z.string() })),
      }),
    ),
  }),
  members: z.looseObject({
    members: z.array(
      z.looseObject({
        seat: z.number().nullish(),
        requestSeat: z.number().nullish(),
      }),
    ),
  }),
  groupRequests: z.looseObject({ groupRequests: z.array(key) }),
  wallet: z.looseObject({ wallet: z.looseObject({ coins: z.number().int() }) }),
  messages: z.looseObject({
    messages: z.array(
      z.looseObject({ kind: z.string(), extra: row.nullish() }),
    ),
  }),
  calls: z.looseObject({
    calls: z.array(key.extend({ state: z.string().optional() })),
  }),
  person: z.looseObject({ person: row }),
  reports: z.looseObject({ reports: z.array(row) }),
  log: z.looseObject({
    log: z.array(z.looseObject({ action: z.string(), actor: z.string() })),
  }),
  scopes: z.looseObject({ scopes: z.array(z.string()) }),
  config: z.looseObject({ config: row }),
  settings: z.looseObject({ config: row, version: z.number() }),
  balance: z.looseObject({
    coins: z.number(),
    number: z.string(),
    entries: z.array(row),
  }),
  art: z.looseObject({ art: z.array(z.looseObject({ id: z.number() })) }),
  contentRevision: z.looseObject({ contentRevision: z.string() }),
  revision: z.looseObject({ revision: z.string() }),
  collections: z.looseObject({
    collections: z.array(
      z.looseObject({ id: z.number(), backgroundId: z.number() }),
    ),
  }),
  retained: z.looseObject({
    wallet: z.looseObject({ coins: z.number() }),
    collections: z.array(row),
    retained: z.array(row),
  }),
  gifts: z.looseObject({ gifts: z.array(row) }),
};

const wardrobe = z.object({
  catalog: z.array(
    z.object({
      kind: z.enum(['frame', 'bubble']),
      id: z.number().int().positive(),
      monthlyPrice: z.number().positive(),
      permanentPrice: z.number().positive(),
    }),
  ),
  collections: z.array(z.object({ id: z.number(), title: z.string().min(1) })),
  equipped: z.object({ bubble: z.number(), frame: z.number() }),
  wallet: z.object({ coins: z.number() }),
  favorites: z.array(z.object({ itemId: z.number(), kind: z.string() })),
  owned: z.array(z.object({ expiresAt: z.string().nullable() })),
  history: z.array(
    z.object({ price: z.number(), items: z.array(z.unknown()) }),
  ),
});

describe('YOYO social API in an isolated schema', () => {
  let app: INestApplication<App>, http: ReturnType<typeof request>;
  let pat: string,
    lee: string,
    kai: string,
    patId: string,
    leeId: string,
    kaiId: string;
  const schema = 'yoyo_test_' + randomUUID().replaceAll('-', '');
  const pool = new Pool({
    host: process.env.POSTGRES_HOST ?? 'localhost',
    port: Number(process.env.POSTGRES_PORT ?? 15432),
    database: process.env.POSTGRES_DB ?? 'yoyo',
    user: process.env.POSTGRES_USER ?? 'yoyo',
    password: process.env.POSTGRES_PASSWORD ?? 'yoyo_dev_password',
  });
  const prefix = '/api/v1/';
  const get = (token: string, path: string) =>
    http.get(prefix + path).set('authorization', 'Bearer ' + token);
  const post = (token: string, path: string, body: object = {}) =>
    http
      .post(prefix + path)
      .set('authorization', 'Bearer ' + token)
      .send(body);
  async function register(email: string, displayName: string) {
    const res = await http
      .post(prefix + 'auth/register')
      .send({ email, displayName, password: 'integration-test-passphrase' })
      .expect(201);
    return [
      String(result.auth.parse(res.body).token),
      String(result.auth.parse(res.body).user.id),
    ];
  }
  beforeAll(async () => {
    await pool.query('create schema ' + schema);
    process.env.YOYO_TEST_SCHEMA = schema;
    const module = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();
    app = module.createNestApplication();
    app.setGlobalPrefix('api/v1');
    await app.listen(0, '127.0.0.1');
    http = request(app.getHttpServer());
    [pat, patId] = await register('pat@example.test', '阿柏');
    [lee, leeId] = await register('lee@example.test', '小李');
    [kai, kaiId] = await register('kai@example.test', '凯凯');
  }, 25000);
  afterAll(async () => {
    if (app) await app.close();
    await pool.query('drop schema if exists ' + schema + ' cascade');
    await pool.end();
    delete process.env.YOYO_TEST_SCHEMA;
    const root = resolve(
      process.env.CONTENT_ASSET_ROOT ??
        process.env.DECORATION_ASSET_ROOT ??
        '.content-assets',
    );
    const testRoot = resolve(root, schema);
    if (dirname(testRoot) === root && /^yoyo_test_[a-f0-9]{32}$/.test(schema)) {
      await rm(testRoot, { recursive: true, force: true });
    }
  });

  it('health and session lifecycle, no sample conversations on a new account', async () => {
    await http
      .get(prefix + 'health')
      .expect(200)
      .expect((r) => expect(result.status.parse(r.body).status).toBe('ok'));
    await http.get(prefix + 'sync').expect(401);
    const account = await get(pat, 'sync').expect(200);
    expect(result.conversations.parse(account.body).conversations).toEqual([]);
    expect(result.users.parse(account.body).users).toEqual([]);
    expect(
      result.officialAccounts.parse(account.body).officialAccounts,
    ).toEqual([
      expect.objectContaining({ id: 'official-yoyo', official: true }),
    ]);
    await http
      .post(prefix + 'auth/sandbox')
      .send({ id: patId })
      .expect(400);
    const device = await http
      .post(prefix + 'auth/login')
      .send({
        account: result.account.parse(account.body).me.number,
        password: 'integration-test-passphrase',
        device: 'iPhone',
      })
      .expect(201);
    const devices = await get(pat, 'auth/devices').expect(200);
    expect(result.data.parse(devices.body).data).toHaveLength(2);
    await post(
      pat,
      'auth/devices/' + result.data.parse(devices.body).data[1].id + '/revoke',
    ).expect(201);
    await get(result.token.parse(device.body).token, 'sync').expect(401);
  });
  it('exposes the official account and delivers admin broadcasts as unread chat messages', async () => {
    const admin = {
      'x-yoyo-admin-key': process.env.YOYO_DEV_ADMIN_KEY ?? 'local-admin-key',
    };
    await http.get(prefix + 'admin/official/messages').expect(401);
    const published = await http
      .post(prefix + 'admin/official/publish')
      .set(admin)
      .send({ title: '测试通知', text: '来自 YOYO 官方的测试通知' })
      .expect(201);
    expect(published.body).toMatchObject({ ok: true });
    expect(
      result.recipients.parse(published.body).recipients,
    ).toBeGreaterThanOrEqual(3);
    const history = await http
      .get(prefix + 'admin/official/messages')
      .set(admin)
      .expect(200);
    expect(result.data.parse(history.body).data).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          body: '来自 YOYO 官方的测试通知',
          recipients: expect.any(Number) as unknown,
        }),
      ]),
    );
    const sync = await get(pat, 'sync').expect(200);
    expect(result.officialAccounts.parse(sync.body).officialAccounts).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          id: 'official-yoyo',
          displayName: 'YOYO 官方',
          official: true,
          status: '在线',
        }),
      ]),
    );
    const conversation = result.conversations
      .parse(sync.body)
      .conversations.find((row) => row.peerId === 'official-yoyo');
    expect(conversation).toMatchObject({ title: 'YOYO 官方', unread: 1 });
    const page = await get(
      pat,
      'chats/' + conversation!.id + '/messages',
    ).expect(200);
    expect(result.data.parse(page.body).data).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          senderId: 'official-yoyo',
          body: '来自 YOYO 官方的测试通知',
          extra: expect.objectContaining({
            official: true,
            title: '测试通知',
          }) as unknown,
        }),
      ]),
    );
  });
  it('retires channels and memberships and rejects profile writes to paid slots', async () => {
    const snapshot = result.snapshot.parse(
      (await get(pat, 'sync').expect(200)).body,
    );
    expect(snapshot.me).not.toHaveProperty('tier');
    expect(snapshot.flags['social.channels']).toBeUndefined();
    expect(snapshot.flags['commerce.decorations.buy']).toBe(true);
    await post(pat, 'profile/tier', { tier: 'VIP' }).expect(404);
    await post(pat, 'groups', { kind: 'channel', title: '旧频道' }).expect(400);
    await post(pat, 'profile', { profile: { frame: 1, bubble: 2 } }).expect(
      400,
    );
    await post(pat, 'decorations/equip', { kind: 'frame', itemId: 1 }).expect(
      400,
    );
  });
  it('charges once, extends 30 days, and restores defaults on expiry for both viewers', async () => {
    const [customer, uid] = await register('decor@example.test', '星河');
    const shop = async () =>
      wardrobe.parse((await get(customer, 'decorations').expect(200)).body);
    const start = await shop();
    expect(start.collections.length).toBeGreaterThanOrEqual(5);
    expect(start.catalog).toHaveLength(start.collections.length * 2);
    for (const series of start.collections) {
      expect(
        start.catalog
          .filter((item) => item.id === series.id)
          .map((item) => item.kind)
          .sort(),
      ).toEqual(['bubble', 'frame']);
    }
    expect(start.equipped).toEqual({ frame: 0, bubble: 0 });
    const monthly = {
      kind: 'bubble',
      itemId: 1,
      plan: 'monthly',
      clientId: randomUUID(),
      equip: true,
    };
    const buy = (b: object) => post(customer, 'decorations/purchase', b);
    const results = await Promise.all([
      buy(monthly).expect(201),
      buy(monthly).expect(201),
    ]);
    expect(
      results.filter(
        (r) =>
          z.object({ alreadyProcessed: z.boolean().optional() }).parse(r.body)
            .alreadyProcessed,
      ),
    ).toHaveLength(1);
    const first = await shop();
    expect(first.wallet.coins).toBe(110);
    expect(first.equipped.bubble).toBe(1);
    const firstExpiry = Date.parse(first.owned[0].expiresAt ?? '');
    expect(Math.abs(firstExpiry - Date.now() - 30 * 86400000)).toBeLessThan(
      60000,
    );
    await buy({ ...monthly, clientId: randomUUID() }).expect(201);
    const next = await shop();
    expect(Date.parse(next.owned[0].expiresAt ?? '') - firstExpiry).toBe(
      30 * 86400000,
    );
    expect(next.wallet.coins).toBe(100);
    const frame = { kind: 'frame', itemId: 1, plan: 'permanent', equip: true };
    await buy({ ...frame, itemId: 5, clientId: randomUUID() }).expect(400);
    await Promise.all(
      [1, 2].map(() => buy({ ...frame, clientId: randomUUID() }).expect(201)),
    );
    expect((await shop()).wallet.coins).toBe(20);
    await post(customer, 'profile', { profile: { cover: 4 } }).expect(201);
    const view = async () =>
      z
        .object({ person: z.object({ profile: z.unknown() }) })
        .parse((await get(lee, 'users/' + uid).expect(200)).body).person
        .profile;
    expect(await view()).toMatchObject({ frame: 1, bubble: 1, cover: 4 });
    await pool.query(
      `update ${schema}.user_decoration_items set expires_at=now()-interval '1 second' where member=$1 and kind='bubble'`,
      [uid],
    );
    expect((await shop()).equipped).toEqual({ frame: 1, bubble: 0 });
    expect(await view()).toMatchObject({ frame: 1, bubble: 0, cover: 4 });
    expect((await get(customer, 'sync')).body).toMatchObject({
      me: { profile: { bubble: 0 } },
    });
    await post(customer, 'decorations/equip', {
      kind: 'bubble',
      itemId: 1,
    }).expect(400);
    await post(customer, 'decorations/equip', {
      kind: 'frame',
      itemId: 0,
    }).expect(201);
    expect((await shop()).equipped.frame).toBe(0);
    await post(customer, 'decorations/equip', {
      kind: 'frame',
      itemId: 1,
    }).expect(201);
    expect((await shop()).wallet.coins).toBe(20);
  });
  it('saves collections privately, applies a full look and charges only for missing items', async () => {
    const [buyer] = await register('wardrobe@example.test', '小白');
    const read = async (token = buyer) =>
      wardrobe.parse((await get(token, 'decorations').expect(200)).body);
    const favorite = { kind: 'set', itemId: 1, saved: true };
    await post(buyer, 'decorations/favorite', favorite).expect(201);
    await post(buyer, 'decorations/favorite', favorite).expect(201);
    expect((await read()).favorites).toEqual([{ kind: 'set', itemId: 1 }]);
    expect((await read(lee)).favorites).toEqual([]);
    await post(buyer, 'decorations/favorite', {
      ...favorite,
      saved: false,
    }).expect(201);
    expect((await read()).favorites).toEqual([]);
    await post(buyer, 'profile', {
      profile: { cover: 9 },
      settings: { wallpaper: 13, appearance: 5 },
    }).expect(201);
    await post(buyer, 'profile', { settings: { wallpaper: 999 } }).expect(400);
    await post(buyer, 'profile', { settings: { appearance: 99 } }).expect(400);
    expect((await get(buyer, 'sync')).body).toMatchObject({
      me: { settings: { appearance: 5, wallpaper: 13 } },
    });
    await post(buyer, 'profile', { settings: { appearance: 0 } }).expect(201);
    const frame = {
      kind: 'frame',
      itemId: 1,
      plan: 'permanent',
      clientId: randomUUID(),
    };
    await post(buyer, 'decorations/purchase', frame).expect(201);
    await post(buyer, 'decorations/equip', { kind: 'set', itemId: 1 }).expect(
      400,
    );
    const set = {
      kind: 'set',
      itemId: 1,
      equip: true,
      plan: 'monthly',
      clientId: randomUUID(),
      expectedPrice: 10,
    };
    await post(buyer, 'decorations/purchase', {
      ...set,
      expectedPrice: 22,
    }).expect(400);
    await post(buyer, 'decorations/purchase', set).expect(201);
    await post(buyer, 'decorations/purchase', set).expect(201);
    const shop = await read();
    expect(shop.wallet.coins).toBe(30);
    expect(shop.equipped).toEqual({ bubble: 1, frame: 1 });
    expect(shop.history).toHaveLength(2);
    expect(shop.history[0].price).toBe(10);
    expect(shop.history[0].items).toHaveLength(1);
    await post(buyer, 'decorations/purchase', {
      ...set,
      itemId: 3,
      clientId: randomUUID(),
      expectedPrice: 33,
    }).expect(400);
    expect((await read()).owned).toHaveLength(2);
    await post(buyer, 'decorations/equip', { kind: 'set', itemId: 0 }).expect(
      201,
    );
    expect((await read()).equipped).toEqual({ frame: 0, bubble: 0 });
    await post(buyer, 'decorations/equip', { kind: 'set', itemId: 1 }).expect(
      201,
    );
    expect((await read()).wallet.coins).toBe(30);
    expect((await get(buyer, 'sync')).body).toMatchObject({
      me: { profile: { cover: 9 }, settings: { appearance: 0, wallpaper: 13 } },
    });
  });
  it('resolves friend requests on both accounts, keeps notes private and enforces blocking', async () => {
    const q = await get(
      pat,
      'users/search?q=' + encodeURIComponent('小李'),
    ).expect(200);
    expect(result.data.parse(q.body).data[0].id).toBe(leeId);
    const r = await post(pat, 'contacts/request', {
      peer: leeId,
      note: '你好',
    }).expect(201);
    await post(pat, 'contacts/request', { peer: leeId }).expect(409);
    await post(kai, 'contacts/requests/' + result.id.parse(r.body).id, {
      accept: true,
    }).expect(404);
    await post(lee, 'contacts/requests/' + result.id.parse(r.body).id, {
      accept: true,
      note: '同桌',
      label: '同学',
    }).expect(201);
    const a = await get(lee, 'sync').expect(200);
    expect(result.users.parse(a.body).users[0]).toMatchObject({
      title: '同桌',
      friend: true,
      label: '同学',
    });
    expect(
      result.account.parse((await get(pat, 'sync')).body).me.displayName,
    ).toBe('阿柏');
    await post(lee, 'contacts/' + patId, {
      starred: true,
      following: true,
    }).expect(201);
    await post(kai, 'contacts/' + patId, { blocked: true }).expect(201);
    await post(pat, 'contacts/request', { peer: kaiId }).expect(403);
    await post(kai, 'contacts/' + patId, { blocked: false }).expect(201);
  });

  it('sends and retries once, read positions are explicit, local hide differs from recall', async () => {
    const thread = result.id.parse(
      (await post(pat, 'dialogs/' + leeId).expect(201)).body,
    ).id;
    const path = 'chats/' + thread;
    const message = { text: '下周见', clientId: 'same_message_0001' };
    const [r1, r2] = await Promise.all([
      post(pat, path + '/messages', message).expect(201),
      post(pat, path + '/messages', message).expect(201),
    ]);
    expect(r1.body).toEqual(r2.body);
    await get(kai, path + '/messages').expect(404);
    await post(kai, path + '/messages', message).expect(404);
    const list = await get(lee, path + '/messages').expect(200);
    expect(result.data.parse(list.body).data.at(-1)).toMatchObject({
      body: '下周见',
      senderId: patId,
      kind: 'text',
    });
    expect(
      result.conversations.parse((await get(lee, 'sync')).body).conversations[0]
        .unread,
    ).toBe(1);
    await post(lee, path + '/preferences', {
      read: result.seq.parse(r1.body).seq,
    }).expect(201);
    expect(
      result.conversations.parse((await get(lee, 'sync')).body).conversations[0]
        .unread,
    ).toBe(0);
    await post(lee, path + '/preferences', {
      marked: true,
      pinned: true,
      muted: true,
    }).expect(201);
    expect(
      result.conversations.parse((await get(lee, 'sync')).body)
        .conversations[0],
    ).toMatchObject({
      marked: true,
      pinned: true,
      muted: true,
      unread: 1,
    });
    const action = 'messages/' + result.id.parse(r1.body).id + '/action';
    await post(lee, action, { action: 'save', value: true }).expect(201);
    await post(lee, action, { action: 'react', emoji: '👍' }).expect(201);
    expect(
      result.data.parse((await get(lee, 'history?kind=saved')).body).data[0]
        .reactions?.[0].emoji,
    ).toBe('👍');
    const reply = await post(lee, path + '/messages', {
      text: '好的',
      quote: result.id.parse(r1.body).id,
    }).expect(201);
    expect(
      result.data.parse((await get(pat, path + '/messages')).body).data.at(-1)
        ?.quote?.body,
    ).toBe('下周见');
    await post(lee, action, { action: 'recall' }).expect(403);
    await post(pat, action, { action: 'recall' }).expect(201);
    expect(
      result.data.parse((await get(lee, path + '/messages')).body).data.at(-1)
        ?.quote?.body,
    ).toBe('撤回了一条消息');
    expect(
      result.data.parse((await get(lee, 'history?kind=saved')).body).data,
    ).toHaveLength(0);
    await post(pat, 'messages/' + result.id.parse(reply.body).id + '/action', {
      action: 'delete',
    }).expect(201);
    expect(
      result.data.parse((await get(pat, path + '/messages')).body).data.at(-1)
        ?.kind,
    ).toBe('recalled');
    expect(
      result.data.parse((await get(lee, path + '/messages')).body).data.at(-1)
        ?.body,
    ).toBe('好的');
    await post(lee, path + '/preferences', { hide: true }).expect(201);
    expect(
      result.conversations.parse((await get(lee, 'sync')).body).conversations[0]
        .hidden,
    ).toBe(true);
    await post(pat, path + '/messages', { text: '再次出现' }).expect(201);
    expect(
      result.conversations.parse((await get(lee, 'sync')).body).conversations[0]
        .hidden,
    ).toBe(false);
  });

  it('enforces group membership, approval, invitations, @mentions, voting, silence and removal', async () => {
    const group = await post(pat, 'groups', {
      title: '今晚吃什么',
      members: [leeId],
    }).expect(201);
    const chat = result.id.parse(group.body).id,
      base = 'groups/' + chat;
    expect(
      result.members.parse((await get(pat, base)).body).members,
    ).toHaveLength(2);
    await post(lee, base + '/settings', { announcement: '越权' }).expect(403);
    await post(pat, base + '/settings', {
      announcement: '今晚六点',
      welcome: '欢迎你！',
    }).expect(201);
    await post(kai, base + '/join', { note: '我也想加入' }).expect(201);
    const req = result.groupRequests.parse((await get(pat, 'sync')).body)
      .groupRequests[0];
    await post(kai, 'group-requests/' + req.id, { accept: true }).expect(404);
    await post(lee, 'group-requests/' + req.id, { accept: true }).expect(403);
    await post(pat, 'group-requests/' + req.id, { accept: true }).expect(201);
    expect(
      result.members.parse((await get(kai, base)).body).members,
    ).toHaveLength(3);
    const p = 'chats/' + chat + '/messages';
    const vote = await post(kai, p, {
      kind: 'poll',
      text: '吃什么',
      options: ['面', '粥'],
      mentions: [leeId],
    }).expect(201);
    await post(lee, 'messages/' + result.id.parse(vote.body).id + '/action', {
      action: 'vote',
      choice: 1,
    }).expect(201);
    expect(
      result.data.parse((await get(kai, p)).body).data.at(-1)?.votes?.[0]
        .choice,
    ).toBe(1);
    await post(pat, base + '/member', { peer: leeId, action: 'admin' }).expect(
      201,
    );
    await post(lee, base + '/member', { peer: kaiId, action: 'mute' }).expect(
      201,
    );
    await post(kai, p, { text: '禁言后不能发送' }).expect(403);
    await post(lee, base + '/member', { peer: kaiId, action: 'remove' }).expect(
      201,
    );
    await get(kai, p).expect(404);
    await post(lee, base + '/member', { peer: leeId, action: 'leave' }).expect(
      201,
    );
    await post(pat, base + '/invite', { members: [leeId] }).expect(201);
    const invitation = result.groupRequests.parse((await get(lee, 'sync')).body)
      .groupRequests[0];
    await post(lee, 'group-requests/' + invitation.id, { accept: true }).expect(
      201,
    );
    await post(pat, base + '/member', {
      peer: leeId,
      action: 'transfer',
    }).expect(201);
    await post(lee, base + '/member', { peer: leeId, action: 'close' }).expect(
      201,
    );
    await get(pat, p).expect(404);
  });

  it('authorizes private media, file ranges, forwarding and visibility of comments and reshares', async () => {
    const upload = async (kind: string, name: string, data: Buffer) =>
      http
        .post(prefix + 'media/' + kind)
        .set('authorization', 'Bearer ' + pat)
        .attach('file', data, name)
        .expect(201);
    const file = await upload('file', '课件.txt', Buffer.from('abcdef'));
    const media = 'media/' + result.id.parse(file.body).id;
    expect(result.name.parse(file.body).name).toBe('课件.txt');
    await get(lee, media).expect(404);
    const chat = result.id.parse((await post(pat, 'dialogs/' + leeId)).body).id;
    const msg = await post(pat, 'chats/' + chat + '/messages', {
      kind: 'file',
      mediaId: result.id.parse(file.body).id,
    }).expect(201);
    const range = await get(lee, media).set('Range', 'bytes=2-4').expect(206);
    expect(z.instanceof(Buffer).parse(range.body).toString()).toBe('cde');
    await get(kai, media).expect(404);
    const self = result.id.parse((await post(lee, 'dialogs/' + leeId)).body).id;
    await post(lee, 'chats/' + self + '/messages', {
      forward: result.id.parse(msg.body).id,
    }).expect(201);
    await post(pat, 'messages/' + result.id.parse(msg.body).id + '/action', {
      action: 'recall',
    }).expect(201);
    await get(lee, media).expect(200);
    const png = await upload(
      'image',
      '图.png',
      Buffer.from(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAen63NgAAAAASUVORK5CYII=',
        'base64',
      ),
    );
    const entry = await post(pat, 'posts', {
      text: '周末',
      media: [result.id.parse(png.body).id],
      album: '日常',
    }).expect(201);
    const path = 'posts/' + result.id.parse(entry.body).id + '/action';
    await get(lee, 'media/' + result.id.parse(png.body).id).expect(200);
    await get(kai, 'media/' + result.id.parse(png.body).id).expect(404);
    await post(kai, path, { action: 'comment', text: '无权访问' }).expect(404);
    await post(lee, path, { action: 'like', value: true }).expect(201);
    await post(lee, path, { action: 'save', value: true }).expect(201);
    await post(lee, path, { action: 'comment', text: '周末愉快' }).expect(201);
    const original = result.post.parse(
      (await get(lee, 'posts?scope=saved').expect(200)).body,
    ).data[0];
    expect(original.media[0].id).toBe(result.id.parse(png.body).id);
    expect(original.likes[0].id).toBe(leeId);
    expect(original.comments[0].body).toBe('周末愉快');
    await post(pat, path, {
      action: 'comment',
      text: '谢谢',
      reply: original.comments[0].id,
    }).expect(201);
    await post(lee, 'posts', {
      shared: result.id.parse(entry.body).id,
      visibility: 'public',
    }).expect(201);
    expect(
      result.data.parse((await get(kai, 'posts?owner=' + leeId)).body).data[0]
        .original,
    ).toBeNull();
    await post(pat, path, { action: 'visibility', value: 'private' }).expect(
      201,
    );
    expect(
      result.data.parse((await get(lee, 'posts?scope=saved')).body).data,
    ).toHaveLength(0);
    await get(lee, 'media/' + result.id.parse(png.body).id).expect(404);
    await post(pat, path, { action: 'delete' }).expect(201);
  });

  it('separates friends space from the public plaza by post visibility', async () => {
    const friendPost = String(
      result.id.parse(
        (
          await post(lee, 'posts', {
            text: '好友空间动态',
            visibility: 'friends',
            clientId: randomUUID(),
          }).expect(201)
        ).body,
      ).id,
    );
    const publicPost = String(
      result.id.parse(
        (
          await post(kai, 'posts', {
            text: '广场公开动态',
            visibility: 'public',
            clientId: randomUUID(),
          }).expect(201)
        ).body,
      ).id,
    );
    const privatePost = String(
      result.id.parse(
        (
          await post(lee, 'posts', {
            text: '仅自己可见',
            visibility: 'private',
            clientId: randomUUID(),
          }).expect(201)
        ).body,
      ).id,
    );
    const friends = result.data.parse(
      (await get(pat, 'posts?scope=feed').expect(200)).body,
    ).data;
    expect(friends.map((item) => item.id)).toContain(friendPost);
    expect(friends.map((item) => item.id)).not.toContain(publicPost);
    expect(friends.map((item) => item.id)).not.toContain(privatePost);
    const plaza = result.data.parse(
      (await get(pat, 'posts?scope=discover').expect(200)).body,
    ).data;
    expect(plaza.map((item) => item.id)).toContain(publicPost);
    expect(plaza.map((item) => item.id)).not.toContain(friendPost);
    expect(plaza.map((item) => item.id)).not.toContain(privatePost);
  });

  it('routes audio and video calls, accepts only the recipient and records a single result', async () => {
    const thread = result.id.parse(
      (await post(pat, 'dialogs/' + leeId)).body,
    ).id;
    for (const mode of ['video', 'audio']) {
      const start = await post(pat, 'chats/' + thread + '/call', {
        mode,
      }).expect(201);
      const path = 'calls/' + result.id.parse(start.body).id + '/action';
      expect(
        result.calls.parse((await get(lee, 'sync')).body).calls[0],
      ).toMatchObject({
        mode,
        myState: 'invited',
        caller: patId,
      });
      await post(kai, path, { action: 'accept' }).expect(404);
      if (mode === 'audio') {
        await post(lee, path, { action: 'accept' }).expect(201);
        expect(
          result.calls.parse((await get(pat, 'sync')).body).calls[0].state,
        ).toBe('active');
        await post(lee, path, { action: 'heartbeat' }).expect(201);
        await post(pat, path, { action: 'end' }).expect(201);
      } else await post(lee, path, { action: 'decline' }).expect(201);
      expect(
        result.calls.parse((await get(lee, 'sync')).body).calls,
      ).toHaveLength(0);
      expect(
        result.data
          .parse((await get(pat, 'chats/' + thread + '/messages')).body)
          .data.at(-1),
      ).toMatchObject({ kind: 'call', extra: { mode } });
    }
  });

  function frame(client: WebSocket, type: string) {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        client.off('message', read);
        reject(Error('No event ' + type));
      }, 2500);
      function read(b: Buffer) {
        const msg = JSON.parse(b.toString()) as { type: string };
        if (msg.type === type) {
          clearTimeout(timer);
          client.off('message', read);
          resolve(msg);
        }
      }
      client.on('message', read);
    });
  }

  it('notifies two authenticated clients of typing, delivery, and read position without sending the message in a socket frame', async () => {
    const chat = result.id.parse(
      (await post(pat, 'dialogs/' + leeId).expect(201)).body,
    ).id;
    const url = (await app.getUrl()).replace(/^http/, 'ws') + prefix + 'events';
    const sockets = [pat, lee].map(
      (token) =>
        new WebSocket(url, { headers: { authorization: 'Bearer ' + token } }),
    );
    try {
      await Promise.all(sockets.map((s) => frame(s, 'connected')));
      const writing = frame(sockets[1], 'typing');
      sockets[0].send(JSON.stringify({ type: 'typing', chat }));
      expect(await writing).toEqual({ type: 'typing', id: chat });
      const received = frame(sockets[1], 'chat');
      const msg = await post(pat, 'chats/' + chat + '/messages', {
        text: '实时消息测试',
      }).expect(201);
      expect(await received).toEqual({ type: 'chat', id: chat });
      const seen = frame(sockets[0], 'seen');
      await post(lee, 'chats/' + chat + '/preferences', {
        read: result.seq.parse(msg.body).seq,
      }).expect(201);
      expect(await seen).toEqual({ type: 'seen', id: chat });
      expect(
        result.conversations.parse((await get(pat, 'sync')).body).conversations,
      ).toContainEqual(
        expect.objectContaining({
          id: chat,
          peerSeen: result.seq.parse(msg.body).seq,
        }),
      );
    } finally {
      for (const s of sockets) s.terminate();
    }
  });
  it('loads older history without gaps, clearing one device owner does not erase a peer’s copy', async () => {
    const chat = result.id.parse(
      (await post(pat, 'dialogs/' + leeId).expect(201)).body,
    ).id;
    const path = 'chats/' + chat;
    for (let i = 0; i < 62; i++)
      await post(pat, path + '/messages', { text: '分页-' + i }).expect(201);
    const page = await get(lee, path + '/messages').expect(200);
    expect(result.more.parse(page.body).more).toBe(true);
    expect(result.data.parse(page.body).data).toHaveLength(60);
    const older = await get(
      lee,
      path + '/messages?before=' + result.data.parse(page.body).data[0].seq,
    ).expect(200);
    expect(result.data.parse(older.body).data.at(-1)?.body).toBe('分页-1');
    expect(result.data.parse(page.body).data[0].body).toBe('分页-2');
    await post(lee, path + '/preferences', { clear: true }).expect(201);
    expect(
      result.data.parse((await get(lee, path + '/messages')).body).data,
    ).toHaveLength(0);
    expect(
      result.data.parse((await get(pat, path + '/messages')).body).data.at(-1)
        ?.body,
    ).toBe('分页-61');
  }, 20000);

  it('supports nudges inside the conversation and read-all across chats, with private profile levels', async () => {
    const chat = result.id.parse(
      (await post(pat, 'dialogs/' + leeId).expect(201)).body,
    ).id;
    await post(pat, 'profile', {
      profile: { hideLevel: true },
    }).expect(201);
    const friend = await get(lee, 'users/' + patId).expect(200);
    expect(result.person.parse(friend.body).person.accountLevel).toBeNull();
    expect(
      result.account.parse((await get(pat, 'sync')).body).me.accountLevel,
    ).toEqual(expect.any(Number));
    await post(pat, 'chats/' + chat + '/nudge', { peer: kaiId }).expect(404);
    await post(pat, 'chats/' + chat + '/nudge', { peer: leeId }).expect(201);
    expect(
      result.data
        .parse((await get(lee, 'chats/' + chat + '/messages')).body)
        .data.at(-1),
    ).toMatchObject({ kind: 'nudge', extra: { peer: leeId } });
    await post(lee, 'inbox/read').expect(201);
    expect(
      result.conversations
        .parse((await get(lee, 'sync')).body)
        .conversations.every((c: { unread: number }) => c.unread === 0),
    ).toBe(true);
  });

  it('loads pending reports, reviews them, persists changes and applies restrictions', async () => {
    const admin = {
      'x-yoyo-admin-key': process.env.YOYO_DEV_ADMIN_KEY ?? 'local-admin-key',
    };
    const report = await post(lee, 'reports', {
      kind: 'feedback',
      target: leeId,
      body: '测试反馈',
    }).expect(201);
    await http.get(prefix + 'admin/review').expect(401);
    const queue = await http
      .get(prefix + 'admin/review')
      .set(admin)
      .expect(200);
    expect(result.reports.parse(queue.body).reports).toContainEqual(
      expect.objectContaining({ id: result.id.parse(report.body).id }),
    );
    await http
      .post(prefix + 'admin/review')
      .set(admin)
      .send({
        target: result.id.parse(report.body).id,
        action: 'resolve',
        reason: '已核对',
      })
      .expect(201);
    const phone = result.account.parse(
      (await get(lee, 'sync').expect(200)).body,
    ).me.number;
    const path = prefix + 'admin/users/' + phone + '/restrictions';
    const records = await http.get(path).set(admin).expect(200);
    expect(records.body).toMatchObject({ user: { id: leeId }, data: [] });
    await http
      .get(prefix + 'admin/users/absent-id/restrictions')
      .set(admin)
      .expect(404);
    const rule = await http
      .post(path)
      .set(admin)
      .send({
        featureKey: 'social.dynamic.publish',
        effect: 'deny',
        reason: '审核测试',
      })
      .expect(201);
    await post(lee, 'posts', { text: '不能发布' }).expect(403);
    await http
      .delete(prefix + 'admin/restrictions/' + result.id.parse(rule.body).id)
      .set(admin)
      .expect(200);
    const updated = await http
      .get(prefix + 'admin/review')
      .set(admin)
      .expect(200);
    expect(result.reports.parse(updated.body).reports).not.toContainEqual(
      expect.objectContaining({ id: result.id.parse(report.body).id }),
    );
    expect(
      result.log
        .parse(updated.body)
        .log.slice(0, 3)
        .map((r: { action: string }) => r.action),
    ).toEqual(['remove', 'restrict', 'resolve']);
  });

  it('combines member, file kind, keyword and local-day boundaries in history', async () => {
    const chat = result.id.parse(
      (await post(pat, 'dialogs/' + leeId).expect(201)).body,
    ).id;
    const path = 'chats/' + chat + '/messages';
    const from = new Date(Date.now() - 60000).toISOString(),
      until = new Date(Date.now() + 60000).toISOString();
    await post(lee, path, { text: '出发时间' }).expect(201);
    await post(pat, path, { text: '出发时间' }).expect(201);
    const match = await get(
      pat,
      path +
        '?sender=' +
        leeId +
        '&kind=text&from=' +
        from +
        '&until=' +
        until +
        '&q=' +
        encodeURIComponent('出发'),
    ).expect(200);
    expect(result.data.parse(match.body).data).toHaveLength(1);
    expect(result.data.parse(match.body).data[0].senderId).toBe(leeId);
    expect(
      result.data.parse((await get(pat, path + '?from=' + until)).body).data,
    ).toHaveLength(0);
  });

  it('rings only selected members and ends when the invited participant declines', async () => {
    const chat = result.id.parse(
      (
        await post(pat, 'groups', {
          title: '讨论组',
          members: [leeId],
          access: 'open',
        }).expect(201)
      ).body,
    ).id;
    await post(kai, 'groups/' + chat + '/join').expect(201);
    await post(pat, 'chats/' + chat + '/call', { mode: 'audio' }).expect(400);
    const call = result.id.parse(
      (
        await post(pat, 'chats/' + chat + '/call', {
          mode: 'video',
          members: [leeId],
        }).expect(201)
      ).body,
    ).id;
    expect(result.calls.parse((await get(lee, 'sync')).body).calls[0].id).toBe(
      call,
    );
    expect(
      result.calls.parse((await get(kai, 'sync')).body).calls,
    ).toHaveLength(0);
    await post(lee, 'calls/' + call + '/action', { action: 'decline' }).expect(
      201,
    );
    expect(
      result.calls.parse((await get(pat, 'sync')).body).calls,
    ).toHaveLength(0);
  });

  it('never grants local administrator access in production', async () => {
    const environment = process.env.NODE_ENV;
    const configured = process.env.YOYO_DEV_ADMIN_KEY;
    try {
      process.env.NODE_ENV = 'production';
      process.env.YOYO_DEV_ADMIN_KEY = 'local-integration-only';
      await http
        .get(prefix + 'admin/me')
        .set('x-yoyo-admin-key', 'local-integration-only')
        .expect(403);
    } finally {
      if (environment == null) delete process.env.NODE_ENV;
      else process.env.NODE_ENV = environment;
      if (configured == null) delete process.env.YOYO_DEV_ADMIN_KEY;
      else process.env.YOYO_DEV_ADMIN_KEY = configured;
    }
  });
  describe('operated catalog', () => {
    const admin = {
      'x-yoyo-admin-key': process.env.YOYO_DEV_ADMIN_KEY ?? 'local-admin-key',
    };
    const adminUrl = prefix + 'admin/';
    const create = (path: string, data: object) =>
      http
        .post(adminUrl + path)
        .set(admin)
        .send(data);
    const patch = (path: string, data: object) =>
      http
        .patch(adminUrl + path)
        .set(admin)
        .send(data);
    async function upload(kind: string, seed: string) {
      const uploaded = await http
        .post(adminUrl + 'content/assets')
        .set(admin)
        .field('kind', kind)
        .attach('file', 'content-seed/' + seed)
        .expect(201);
      return z.uuid().parse(result.id.parse(uploaded.body).id);
    }
    it('persists role membership, checks scopes on every request and records the actual actor', async () => {
      const [writer, user] = await register('writer@example.test', '运营');
      await get(writer, 'admin/me').expect(403);
      const role = String(
        result.id.parse(
          (
            await create('access/roles', {
              name: '装扮运营',
              scopes: ['catalog'],
            }).expect(201)
          ).body,
        ).id,
      );
      await create('access/users', { account: 'demo-user-001', role }).expect(
        404,
      );
      await create('access/users', { account: user, role }).expect(201);
      await get(writer, 'admin/me')
        .expect(200)
        .expect((r) =>
          expect(result.scopes.parse(r.body).scopes).toEqual(['catalog']),
        );
      await get(writer, 'admin/decorations').expect(200);
      await get(writer, 'admin/review').expect(403);
      await get(writer, 'admin/access').expect(403);
      await get(writer, 'admin/points').expect(403);
      await http
        .delete(adminUrl + 'access/roles/' + role)
        .set(admin)
        .expect(400);
      await post(writer, 'admin/content', {
        kind: 'gift',
        title: '草稿',
        price: 1,
      })
        .set('x-admin-actor', 'other')
        .expect(201);
      expect(
        result.log.parse((await http.get(adminUrl + 'review').set(admin)).body)
          .log[0].actor,
      ).toBe(user);
      await patch('access/roles/' + role, {
        name: '审核人员',
        scopes: ['review'],
        version: 1,
      }).expect(200);
      await get(writer, 'admin/content').expect(403);
      expect(
        result.log.parse((await get(writer, 'admin/review').expect(200)).body)
          .log,
      ).toEqual([]);
      await http
        .delete(adminUrl + 'access/users/' + user)
        .set(admin)
        .expect(200);
      await get(writer, 'admin/review').expect(403);
      await http
        .delete(adminUrl + 'access/roles/' + role)
        .set(admin)
        .expect(200);
    });
    it('changes account and space navigation using validated shared configuration', async () => {
      const original = result.settings.parse(
        (
          await http
            .get(adminUrl + 'config')
            .set(admin)
            .expect(200)
        ).body,
      );
      await patch('config', {
        ...original,
        config: { ...original.config, seats: [2, 4] },
      }).expect(400);
      await patch('config', {
        ...original,
        config: {
          ...original.config,
          tabs: ['messages', 'contacts', 'space'],
          carouselSeconds: 0,
          about: '关于我们',
        },
      }).expect(200);
      await patch('config', original).expect(409);
      expect(
        result.config.parse((await http.get(prefix + 'content')).body).config,
      ).toMatchObject({
        tabs: ['messages', 'contacts', 'space'],
        about: '关于我们',
        carouselSeconds: 0,
      });
    });
    it('guards manual adjustments, replays and signup changes through the same points ledger', async () => {
      await patch('points', { signup: 48, previous: 120 }).expect(200);
      const [token, id] = await register('balance@example.test', '积分账户');
      await patch('points', { signup: 120, previous: 48 }).expect(200);
      const path = 'points/' + id;
      const initial = result.balance.parse(
        (
          await http
            .get(adminUrl + path)
            .set(admin)
            .expect(200)
        ).body,
      );
      expect(initial.coins).toBe(48);
      const data = {
        amount: 20,
        clientId: randomUUID(),
        reason: '活动奖励',
        expectedBalance: 48,
      };
      await create(path, data).expect(201);
      await create(path, data).expect(201);
      await create(path, { ...data, amount: 22 }).expect(409);
      await create(path, { ...data, clientId: randomUUID() }).expect(409);
      await create(path, {
        ...data,
        clientId: randomUUID(),
        expectedBalance: 68,
        amount: -69,
      }).expect(400);
      expect(
        result.wallet.parse((await get(token, 'sync')).body).wallet.coins,
      ).toBe(68);
      const after = result.balance.parse(
        (
          await http
            .get(adminUrl + 'points/' + initial.number)
            .set(admin)
            .expect(200)
        ).body,
      );
      expect(after.entries).toHaveLength(2);
      expect(after.entries[0]).toMatchObject({
        kind: 'adjustment',
        amount: 20,
      });
    });
    it('guards drafts, validates images, applies the published template and releases a custom banner', async () => {
      await http.get(adminUrl + 'decorations').expect(401);
      await http.get(adminUrl + 'content').expect(401);
      await http
        .post(adminUrl + 'content/assets')
        .set(admin)
        .field('kind', 'frame')
        .attach('file', Buffer.from('not a picture'), 'test.png')
        .expect(400);
      await http
        .post(adminUrl + 'content/assets')
        .set(admin)
        .field('kind', 'bubble')
        .attach('file', 'content-seed/art/face0.webp')
        .expect(400);
      const frameAsset = await upload('frame', 'dress/frame1.webp');
      const bubbleAsset = await upload('bubble', 'dress/bubble1.webp');
      const bannerAsset = await upload('banner', 'dress/banner2.webp');
      const wallAsset = await upload('wall', 'dress/wall1.webp');
      const carouselAsset = await upload('carousel', 'dress/banner2.webp');
      const created = await create('decorations', {
        title: '联名测试',
        frameAsset,
        bubbleAsset,
        bannerAsset,
        wallAsset,
        featured: true,
        featuredRank: 0,
      }).expect(201);
      const id = Number(result.numeric.parse(created.body).id);
      const path = 'decorations/' + id;
      await http.get(prefix + 'content/assets/' + frameAsset).expect(404);
      await http.get(adminUrl + 'content/assets/' + frameAsset).expect(401);
      await http
        .get(adminUrl + 'content/assets/' + frameAsset)
        .set(admin)
        .expect('Content-Type', /image\/webp/)
        .expect(200);
      expect(
        result.art.parse((await http.get(prefix + 'content')).body).art,
      ).not.toContainEqual(expect.objectContaining({ id }));
      await patch(path, {
        status: 'published',
        version: 1,
        frameAsset: bubbleAsset,
      }).expect(400);
      await patch(path, { status: 'published', version: 1 }).expect(200);
      await patch(path, { slogan: 'stale', version: 1 }).expect(409);
      await http
        .get(prefix + 'content/assets/' + frameAsset)
        .expect('Cache-Control', /immutable/)
        .expect(200);
      const snapshot = await http.get(prefix + 'content').expect(200);
      expect(
        result.contentRevision.parse((await get(pat, 'sync')).body)
          .contentRevision,
      ).toBe(result.revision.parse(snapshot.body).revision);
      const live = result.collections.parse(
        (await get(pat, 'decorations')).body,
      ).collections[0];
      expect(live).toMatchObject({
        id,
        featured: true,
        carouselEnabled: true,
        carouselAsset: null,
        bubbleScale: 5,
        style: {
          frame: {
            renderVersion: 2,
            canvasWidth: 512,
            canvasHeight: 512,
            frameScale: 1,
            frameOffsetX: 0,
            frameOffsetY: 0,
          },
        },
      });
      const backgroundId = Number(live.backgroundId);
      expect(backgroundId).toBeGreaterThan(99);
      await post(pat, 'profile', {
        profile: { cover: backgroundId },
        settings: { wallpaper: backgroundId, appearance: id },
      }).expect(201);
      await patch(path, { carouselAsset, carouselRank: 0, version: 2 }).expect(
        200,
      );
      expect(
        result.collections.parse((await get(pat, 'decorations')).body)
          .collections[0],
      ).toMatchObject({ id, carouselAsset, version: 3 });
      await patch(path, { frameAsset: null }).expect(400);
      await patch(path, { status: 'archived' }).expect(200);
      await post(kai, 'profile', {
        settings: { wallpaper: backgroundId },
      }).expect(400);
      await post(pat, 'profile', {
        settings: { wallpaper: backgroundId },
      }).expect(201);
      await http.get(prefix + 'content/assets/' + wallAsset).expect(200);
    });
    it('pushes geometry-only edits of a published frame with the same asset', async () => {
      const frameAsset = await upload('frame', 'dress/frame2.webp');
      const created = await create('decorations', {
        title: '实时校准',
        status: 'published',
        frameAsset,
      }).expect(201);
      const id = Number(result.numeric.parse(created.body).id);
      const path = 'decorations/' + id;
      const url =
        (await app.getUrl()).replace(/^http/, 'ws') + prefix + 'events';
      const socket = new WebSocket(url, {
        headers: { authorization: 'Bearer ' + pat },
      });
      try {
        await frame(socket, 'connected');
        const before = result.revision.parse(
          (await http.get(prefix + 'content')).body,
        );
        const spec = { frameScale: 0.92, frameOffsetX: -13, frameOffsetY: 17 };
        await Promise.all([
          expect(frame(socket, 'content')).resolves.toMatchObject({
            id: 'decorations',
          }),
          patch(path, { version: 1, style: { frame: spec } }).expect(200),
        ]);
        const snapshot = await http.get(prefix + 'content').expect(200);
        expect(result.revision.parse(snapshot.body).revision).not.toBe(
          before.revision,
        );
        expect(
          result.art.parse(snapshot.body).art.find((a) => a.id === id),
        ).toMatchObject({ frameAsset, style: { frame: spec } });
      } finally {
        socket.terminate();
        await patch(path, { status: 'archived' }).expect(200);
      }
    });
    it('calibrates only the layers of a published frame without changing ownership', async () => {
      const [buyer] = await register('fixed-frame@example.test', '头像框校准');
      const backgroundAsset = await upload('frame', 'dress/frame1.webp');
      const foregroundAsset = await upload('frame', 'dress/frame2.webp');
      const frame = {
        backgroundAsset,
        foregroundAsset,
        frameScale: 0.97,
        frameOffsetX: -16,
        frameOffsetY: 6,
      };
      const created = await create('decorations', {
        title: '双层头像框',
        status: 'published',
        style: { frame, tint: '#23abcd' },
        frameMonthlyPrice: 4,
      }).expect(201);
      const id = Number(result.numeric.parse(created.body).id);
      const path = 'decorations/' + id;
      for (const asset of [backgroundAsset, foregroundAsset]) {
        await http.get(prefix + 'content/assets/' + asset).expect(200);
        await create('content/assets/' + asset + '/archive', {}).expect(400);
      }
      await post(buyer, 'decorations/purchase', {
        kind: 'frame',
        itemId: id,
        plan: 'monthly',
        clientId: randomUUID(),
        expectedPrice: 4,
        equip: true,
      }).expect(201);
      const snapshot = await http.get(prefix + 'content').expect(200);
      for (const style of [
        { avatarScale: 0.5 },
        { opening: 0.7 },
        { frameScale: 1 },
        { frame: { renderVersion: 1 } },
        { frame: { canvasWidth: 1024 } },
        { frame: { avatarSize: 280 } },
        { frame: { avatarOffsetY: 100 } },
        { frame: { frameScale: 0.49 } },
        { frame: { frameScale: 2.51 } },
        { frame: { frameOffsetX: 1025 } },
        { frame: { frameOffsetY: -1025 } },
        { frame: { backgroundAsset: null, foregroundAsset: null } },
      ]) {
        await patch(path, { version: 1, style }).expect(400);
      }
      await patch(path, {
        version: 1,
        style: { frame: { frameOffsetX: 8 } },
      }).expect(200);
      const updated = await http.get(prefix + 'content').expect(200);
      const revision = result.revision.parse(updated.body).revision;
      expect(revision).not.toBe(result.revision.parse(snapshot.body).revision);
      const sync = await get(buyer, 'sync').expect(200);
      expect(result.contentRevision.parse(sync.body).contentRevision).toBe(
        revision,
      );
      expect(result.account.parse(sync.body).me.profile?.frame).toBe(id);
      const entry = result.art.parse(updated.body).art.find((a) => a.id === id);
      expect(entry).toMatchObject({
        style: {
          tint: '#23abcd',
          frame: { ...frame, renderVersion: 2, frameOffsetX: 8 },
        },
      });
      await patch(path, { version: 1, style: { frame } }).expect(409);
      await patch(path, { version: 2, frameBackgroundAsset: null }).expect(200);
      const catalog = result.collections.parse(
        (await get(buyer, 'decorations')).body,
      );
      expect(catalog.collections.find((c) => c.id === id)).toMatchObject({
        frameBackgroundAsset: null,
        frameForegroundAsset: foregroundAsset,
        style: { frame: { backgroundAsset: null, frameOffsetY: 6 } },
      });
      await patch(path, { status: 'archived' }).expect(200);
    });
    it('charges the current price of single items and preserves issued entitlements', async () => {
      const [buyer] = await register('shop-test@example.test', '新品试穿');
      const frameAsset = await upload('frame', 'dress/frame2.webp');
      const id = Number(
        result.numeric.parse(
          (
            await create('decorations', {
              title: '单件',
              frameAsset,
              frameMonthlyPrice: 4,
              status: 'published',
            }).expect(201)
          ).body,
        ).id,
      );
      const path = 'decorations/' + id;
      const receipt = {
        kind: 'frame',
        itemId: id,
        plan: 'monthly',
        clientId: randomUUID(),
        expectedPrice: 4,
        equip: true,
      };
      await post(buyer, 'decorations/purchase', {
        ...receipt,
        kind: 'set',
      }).expect(400);
      await patch(path, { frameMonthlyPrice: 6 }).expect(200);
      await post(buyer, 'decorations/purchase', receipt).expect(400);
      expect(
        result.wallet.parse((await get(buyer, 'decorations')).body).wallet
          .coins,
      ).toBe(120);
      receipt.expectedPrice = 6;
      await post(buyer, 'decorations/purchase', receipt).expect(201);
      await patch(path, { status: 'archived' }).expect(200);
      await post(buyer, 'decorations/purchase', receipt).expect(201);
      await post(buyer, 'decorations/purchase', {
        ...receipt,
        clientId: randomUUID(),
      }).expect(400);
      const after = result.retained.parse(
        (await get(buyer, 'decorations')).body,
      );
      expect(after.wallet.coins).toBe(114);
      expect(after.collections).not.toContainEqual(
        expect.objectContaining({ id }),
      );
      expect(after.retained).toContainEqual(
        expect.objectContaining({ id, frameAsset }),
      );
      await post(buyer, 'decorations/equip', {
        kind: 'frame',
        itemId: 0,
      }).expect(201);
      await post(buyer, 'decorations/equip', {
        kind: 'frame',
        itemId: id,
      }).expect(201);
      expect(
        result.account.parse((await get(buyer, 'sync')).body).me.profile?.frame,
      ).toBe(id);
    });
    it('loads new avatars, backgrounds, stickers and reaction choices, retaining previous message images', async () => {
      const add = async (kind: string, title: string, asset?: string) =>
        Number(
          result.numeric.parse(
            (
              await create('content', {
                kind,
                title,
                status: 'published',
                asset,
              }).expect(201)
            ).body,
          ).id,
        );
      const face = await add(
        'face',
        '新头像',
        await upload('face', 'art/face1.webp'),
      );
      const cover = await add(
        'cover',
        '海边',
        await upload('cover', 'art/cover0.webp'),
      );
      const asset = await upload('sticker', 'art/gift0.webp');
      const sticker = await add('sticker', '贴纸', asset);
      const reaction = await add('reaction', '🪴');
      await post(lee, 'profile', {
        avatarAsset: 'face/' + face,
        profile: { cover },
      }).expect(201);
      await post(lee, 'profile', { avatarAsset: 'cover/' + cover }).expect(400);
      const chat = String(
        result.id.parse((await post(pat, 'dialogs/' + leeId)).body).id,
      );
      const msg = {
        kind: 'sticker',
        text: String(sticker),
        clientId: randomUUID(),
      };
      const sent = await post(pat, 'chats/' + chat + '/messages', msg).expect(
        201,
      );
      const action = 'messages/' + result.id.parse(sent.body).id + '/action';
      await post(lee, action, { action: 'react', emoji: '🪴' }).expect(201);
      await patch('content/reaction/' + reaction, {
        status: 'archived',
      }).expect(200);
      await post(lee, action, { action: 'react', emoji: '🪴' }).expect(400);
      await patch('content/sticker/' + sticker, { status: 'archived' }).expect(
        200,
      );
      await post(pat, 'chats/' + chat + '/messages', {
        ...msg,
        clientId: randomUUID(),
      }).expect(400);
      expect(
        result.data.parse((await get(lee, 'chats/' + chat + '/messages')).body)
          .data,
      ).toContainEqual(
        expect.objectContaining({
          kind: 'sticker',
          extra: expect.objectContaining({ asset }) as unknown,
        }),
      );
      await patch('content/status/0', { status: 'archived' }).expect(400);
      await create('content', { kind: 'category', title: '推荐' }).expect(400);
      await patch('content/entry/0', { status: 'archived' }).expect(400);
    });
  });

  describe('diamonds and rule-based official messages', () => {
    const admin = {
      'x-yoyo-admin-key': process.env.YOYO_DEV_ADMIN_KEY ?? 'local-admin-key',
    };
    const url = prefix + 'admin/';
    const fetchAdmin = (path: string) => http.get(url + path).set(admin);
    const sendAdmin = (path: string, body: object) =>
      http
        .post(url + path)
        .set(admin)
        .send(body);
    const history = (id: string) =>
      fetchAdmin('official/messages?user=' + encodeURIComponent(id));
    const shape = z.object({
      data: z.array(
        z.object({
          id: z.string(),
          body: z.string(),
          extra: z.looseObject({ title: z.string() }),
        }),
      ),
    });
    const getRule = z.looseObject({ id: z.string(), version: z.number() });
    const createImage = async () =>
      result.id.parse(
        (
          await http
            .post(url + 'official/images')
            .set(admin)
            .attach('file', 'content-seed/dress/banner5.webp')
            .expect(201)
        ).body,
      ).id;
    it('searches registered accounts, omits the official account and rejects non-admin users', async () => {
      await get(pat, 'admin/users').expect(403);
      const page = await fetchAdmin(
        'users?q=' + encodeURIComponent('小李'),
      ).expect(200);
      expect(page.body).toMatchObject({
        data: expect.arrayContaining([
          expect.objectContaining({ id: leeId }),
        ]) as unknown,
      });
      const detail = await fetchAdmin('users/' + leeId).expect(200);
      const number = z
        .object({ user: z.object({ number: z.string() }) })
        .parse(detail.body).user.number;
      expect((await fetchAdmin('users?q=' + number)).body).toMatchObject({
        data: [{ id: leeId }],
      });
      await fetchAdmin('users/official-yoyo').expect(404);
      await fetchAdmin('users?page=0').expect(400);
    });
    it('delivers one private image, validates the recipient, and makes retries idempotent', async () => {
      const image = await createImage();
      const path = 'official/images/' + image;
      await get(pat, path).expect(404);
      await fetchAdmin(path).expect(200);
      await http.get(prefix + 'content/assets/' + image).expect(404);
      const body = {
        title: '个人活动',
        text: '仅阿柏接收',
        audience: 'user',
        recipient: patId,
        clientId: randomUUID(),
        image,
      };
      await sendAdmin('official/publish', {
        ...body,
        recipient: undefined,
      }).expect(400);
      await sendAdmin('official/publish', {
        ...body,
        recipient: 'unknown',
      }).expect(404);
      await sendAdmin('official/publish', { ...body, audience: 'all' }).expect(
        400,
      );
      await sendAdmin('official/publish', body)
        .expect(201)
        .expect((r) => expect(r.body).toMatchObject({ recipients: 1 }));
      await sendAdmin('official/publish', body)
        .expect(201)
        .expect((r) =>
          expect(r.body).toMatchObject({ duplicate: true, recipients: 0 }),
        );
      await sendAdmin('official/publish', { ...body, recipient: leeId }).expect(
        409,
      );
      await get(pat, path).expect(200);
      await get(lee, path).expect(404);
      expect(
        shape
          .parse((await history(leeId)).body)
          .data.some((m) => m.id === body.clientId),
      ).toBe(false);
      expect(
        shape
          .parse((await history(patId)).body)
          .data.filter((m) => m.id === body.clientId),
      ).toHaveLength(1);
      await sendAdmin('official/publish', {
        ...body,
        text: '',
        clientId: randomUUID(),
      }).expect(201);
      await http.get(prefix + path).expect(401);
    });
    it('adjusts once and delivers exactly one receipt with the confirmed balance and no internal notes', async () => {
      const [token, id] = await register('diamonds@example.test', '钻石测试');
      const path = 'points/' + id;
      const coins = z.object({ coins: z.number() });
      const start = coins.parse((await fetchAdmin(path)).body).coins;
      const preview = await sendAdmin(path + '/preview', {
        amount: 128,
      }).expect(201);
      const { notices } = z
        .object({ notices: z.array(getRule) })
        .parse(preview.body);
      expect(notices).toHaveLength(1);
      const payload = {
        amount: 128,
        clientId: randomUUID(),
        reason: '内部备注',
        expectedBalance: start,
        expectedNotices: notices.map(({ id, version }) => ({ id, version })),
      };
      await sendAdmin(path, { ...payload, expectedNotices: [] }).expect(409);
      expect(shape.parse((await history(id)).body).data).toHaveLength(0);
      await sendAdmin(path, payload).expect(201);
      await sendAdmin(path, payload).expect(201);
      expect(coins.parse((await fetchAdmin(path)).body).coins).toBe(
        start + 128,
      );
      const messages = shape.parse((await history(id)).body).data;
      expect(messages).toHaveLength(1);
      expect(messages[0].body).toContain('128 钻石');
      expect(messages[0].body).toContain(String(start + 128));
      expect(messages[0].body).not.toContain('内部备注');
      expect(
        result.conversations
          .parse((await get(token, 'sync')).body)
          .conversations.find((t) => t.peerId === 'official-yoyo')?.unread,
      ).toBe(1);
      await sendAdmin(path, { ...payload, clientId: randomUUID() }).expect(409);
    });
    it('simulates typed conditions, sends on upgrade, supports pausing and preserves previous deliveries', async () => {
      const image = await createImage();
      const [token, id] = await register('level@example.test', '小松');
      const rule = {
        name: '升级活动',
        title: '{{name}} 升级',
        body: '从 {{previous}} 到 {{level}}',
        event: 'account.level_up',
        mode: 'all',
        enabled: true,
        conditions: [
          { field: 'level', op: 'gte', value: 3 },
          { field: 'name', op: 'contains', value: '松' },
        ],
        image,
      };
      await sendAdmin('official/templates', {
        ...rule,
        title: '{{invalid}}',
      }).expect(400);
      const created = getRule.parse(
        (await sendAdmin('official/templates', rule).expect(201)).body,
      );
      const endpoint = 'official/templates/' + created.id;
      const values = {
        level: 2,
        previous: 1,
        name: '小松',
        number: '10001',
        balance: 1,
        accountLevel: 1,
      };
      await sendAdmin('official/preview', { rule, values })
        .expect(201)
        .expect((r) => expect(r.body).toMatchObject({ matches: false }));
      await sendAdmin('official/preview', {
        rule: { ...rule, mode: 'any' },
        values,
      })
        .expect(201)
        .expect((r) =>
          expect(r.body).toMatchObject({ matches: true, body: '从 1 到 2' }),
        );
      const change = (previous: number, level: number) =>
        sendAdmin('users/' + id + '/level', {
          previous,
          level,
          reason: '测试升级',
        });
      await change(1, 2).expect(201);
      expect(shape.parse((await history(id)).body).data).toHaveLength(0);
      await change(2, 3).expect(201);
      expect(shape.parse((await history(id)).body).data).toMatchObject([
        { extra: { title: '小松 升级', image }, body: '从 2 到 3' },
      ]);
      const pause = () =>
        http
          .patch(url + endpoint)
          .set(admin)
          .send({ ...rule, enabled: false, version: 1 });
      await pause().expect(200);
      await pause().expect(409);
      await change(3, 4).expect(201);
      await sendAdmin(endpoint + '/remove', { version: 2 }).expect(201);
      await get(token, 'official/images/' + image).expect(200);
      expect(shape.parse((await history(id)).body).data).toHaveLength(1);
    });
  });
  it('keeps story media, views, likes and direct replies within the same 24h audience', async () => {
    const [owner, a] = await register('story-owner@example.test', '小夏');
    const [friend, b] = await register('story-friend@example.test', '小禾');
    const [follower, c] = await register('story-reader@example.test', '一一');
    await pool.query(
      `insert into ${schema}.connections(owner,peer,friend,following)
      values($1,$2,true,true),($2,$1,true,true),($3,$1,false,true)`,
      [a, b, c],
    );
    const upload = await http
      .post(prefix + 'media/image')
      .set('authorization', 'Bearer ' + owner)
      .attach('file', Buffer.from('89504e470d0a1a0a', 'hex'), 'story.png')
      .expect(201);
    const media = result.id.parse(upload.body).id;
    const input = {
      media,
      caption: '',
      clientId: randomUUID(),
      effect: 'gold',
    };
    const create = await post(owner, 'stories', input).expect(201);
    const id = result.id.parse(create.body).id;
    const path = 'stories/' + id;
    const file = 'media/' + media;
    const list = async (token: string) =>
      result.data.parse((await get(token, 'stories').expect(200)).body).data;
    expect(
      (await post(owner, 'stories', input).expect(201)).body,
    ).toMatchObject({ id });
    expect(await list(owner)).toMatchObject([{ id, viewCount: 0, mine: true }]);
    await post(friend, 'stories', input).expect(404);
    await post(owner, path + '/view').expect(404);
    expect(await list(follower)).toEqual([]);
    await get(follower, file).expect(404);
    await post(follower, path + '/like', { value: true }).expect(404);
    await get(friend, file).expect(200);
    const snapshot = await get(friend, 'sync').expect(200);
    expect(snapshot.body).toMatchObject({
      stories: [
        { id, caption: '', effect: 'gold', viewed: false, liked: false },
      ],
    });
    await post(friend, path + '/view').expect(201);
    await post(friend, path + '/like', { value: true }).expect(201);
    await post(friend, path + '/view').expect(201);
    expect(await list(friend)).toMatchObject([
      { viewed: true, liked: true, viewCount: null },
    ]);
    expect(
      (await get(owner, path + '/viewers').expect(200)).body,
    ).toMatchObject({ data: [{ person: { id: b }, liked: true }] });
    await get(friend, path + '/viewers').expect(404);
    await post(friend, path + '/delete').expect(404);
    const chat = result.id.parse(
      (await post(friend, 'dialogs/' + a).expect(201)).body,
    ).id;
    const reply = { kind: 'story', target: id, text: '喜欢这张照片' };
    await post(friend, 'chats/' + chat + '/messages', reply).expect(201);
    await pool.query(
      `update ${schema}.connections set blocked=true where owner=$1 and peer=$2`,
      [a, b],
    );
    expect(await list(friend)).toEqual([]);
    await get(friend, file).expect(404);
    await post(friend, path + '/view').expect(404);
    await pool.query(
      `update ${schema}.connections set blocked=false where owner=$1 and peer=$2`,
      [a, b],
    );
    await pool.query(
      `update ${schema}.stories set expires_at=now()-interval '1 second' where id=$1`,
      [id],
    );
    expect(await list(owner)).toEqual([]);
    expect((await get(friend, 'sync').expect(200)).body).toMatchObject({
      stories: [],
    });
    await get(friend, file).expect(404);
    await post(friend, 'chats/' + chat + '/messages', reply).expect(404);
    await post(friend, path + '/like', { value: false }).expect(404);
    const privateId = result.id.parse(
      (
        await post(owner, 'stories', { media, visibility: 'private' }).expect(
          201,
        )
      ).body,
    ).id;
    expect(await list(friend)).toEqual([]);
    await get(friend, file).expect(404);
    await post(owner, 'stories/' + privateId + '/delete').expect(201);
    expect(await list(owner)).toEqual([]);
    const another = result.id.parse(
      (await post(owner, 'stories', { media }).expect(201)).body,
    ).id;
    await get(friend, file).expect(200);
    await post(owner, 'stories/' + another + '/delete').expect(201);
    await get(friend, file).expect(404);
  }, 15000);
});
