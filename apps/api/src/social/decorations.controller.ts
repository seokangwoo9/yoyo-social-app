import { emitNotice } from './notice-engine';
import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Post,
  UseGuards,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { Actor, AuthGuard } from '../auth/auth.guard';
import { DatabaseService, pointsEnabled } from '../database/database.service';
import { FeatureFlagsService } from '../feature-flags/feature-flags.service';
import { clientKey, parse } from '../common';
import { EventsService } from './events.service';

import {
  collectionFields,
  products,
  forSale,
  slots,
  type Collection,
} from './decoration-catalog';

const kind = z.enum(['frame', 'bubble', 'set']);
const productId = z.number().int().positive().max(2147483647);
const product = z.object({ kind, itemId: productId });
const purchase = product.extend({
  plan: z.enum(['permanent', 'monthly']),
  clientId: clientKey.unwrap(),
  equip: z.boolean().default(false),
  expectedPrice: z.number().int().nonnegative().optional(),
});
const equip = product.extend({ itemId: z.union([z.literal(0), productId]) });
const favorite = product.extend({ saved: z.boolean() });
const selection = (what: z.infer<typeof kind>, item: number) =>
  what === 'set' ? { frame: item, bubble: item } : { [what]: item };

@Controller('decorations')
@UseGuards(AuthGuard)
export class DecorationsController {
  constructor(
    private readonly db: DatabaseService,
    private readonly flags: FeatureFlagsService,
    private readonly events: EventsService,
  ) {}

  @Get()
  async list(@Actor() id: string) {
    const [owned, profile, favorites, history, rows] = await Promise.all([
      this.db.query(
        `select kind,item_id as "itemId",permanent,expires_at as "expiresAt"
         from user_decoration_items where member=$1 and (permanent or expires_at>now())
         order by purchased_at desc`,
        [id],
      ),
      this.db.query<{
        profile: { frame: number; bubble: number };
        coins: number;
      }>(
        'select active_profile(u) as profile,coalesce(w.coins,0) as coins from users u left join wallets w on u.id=w.user_id where u.id=$1',
        [id],
      ),
      this.db.query(
        `select kind,item_id as "itemId" from decoration_favorites where member=$1 order by created_at desc`,
        [id],
      ),
      this.db.query(
        `select created_at as "time", -amount as price, metadata->>'kind' as kind,
          metadata->>'itemId' as "itemId", metadata->>'plan' as plan,metadata->'items' as items
        from ledger_entries where user_id=$1 and kind='decoration'
        and not exists (select 1 from ledger_entries r where r.user_id=$1 and r.kind='decoration_refund'
        and r.metadata->>'testPurchase'=ledger_entries.id)
        order by created_at desc limit 50`,
        [id],
      ),
      this.db.query<Collection>(
        `select ${collectionFields} from decoration_collections
        where status='published' or (released and
           (exists(select 1 from user_decoration_items where member=$1 and item_id=decoration_collections.id)
           or exists(select 1 from decoration_favorites where member=$1 and item_id=decoration_collections.id)
           or exists(select 1 from users u where u.id=$1 and (u.profile->>'cover'=background_id::text
             or u.settings->>'wallpaper'=background_id::text or u.settings->>'appearance'=decoration_collections.id::text))))
        order by featured_rank,id`,
        [id],
      ),
    ]);
    const { profile: p, coins } = profile.rows[0];
    return {
      catalog: rows.rows
        .filter((c) => c.status === 'published')
        .flatMap(products),
      collections: rows.rows.filter((c) => c.status === 'published'),
      retained: rows.rows.filter((c) => c.status !== 'published'),
      serverTime: new Date().toISOString(),
      owned: owned.rows,
      favorites: favorites.rows,
      history: history.rows,
      equipped: { frame: p.frame, bubble: p.bubble },
      wallet: pointsEnabled ? { coins } : undefined,
    };
  }

  @Post('favorite')
  async save(@Actor() id: string, @Body() raw: unknown) {
    const b = parse(favorite, raw);
    if (b.saved) await forSale(this.db, b.itemId, b.kind);
    await this.db.query(
      b.saved
        ? 'insert into decoration_favorites(member,kind,item_id) values($1,$2,$3) on conflict do nothing'
        : 'delete from decoration_favorites where member=$1 and kind=$2 and item_id=$3',
      [id, b.kind, b.itemId],
    );
    return { ok: true };
  }

  @Post('purchase')
  async buy(@Actor() id: string, @Body() raw: unknown) {
    if (!pointsEnabled) throw new BadRequestException('当前未开放钻石兑换');
    this.flags.require('commerce.decorations.buy', id);
    const b = parse(purchase, raw);
    const receipt = await this.db.transaction(async (tx) => {
      // The wallet serializes single items, sets and gifts even for a first purchase.
      const wallet = await tx.query<{ coins: number }>(
        'select coins from wallets where user_id=$1 for update',
        [id],
      );
      const coins = wallet.rows[0]?.coins ?? 0;
      const replay = await tx.query<{ metadata: Record<string, unknown> }>(
        `select metadata from ledger_entries where user_id=$1 and kind='decoration'
          and metadata->>'clientId'=$2`,
        [id, b.clientId],
      );
      const prior = replay.rows[0]?.metadata;
      if (prior) {
        if (
          prior.kind !== b.kind ||
          prior.itemId !== b.itemId ||
          prior.plan !== b.plan ||
          prior.equip !== b.equip
        )
          throw new BadRequestException('请重新确认商品');
        return { ok: true, alreadyProcessed: true, coins };
      }
      const selected = await forSale(tx, b.itemId, b.kind);
      const existing = await tx.query<{
        kind: string;
        permanent: boolean;
        expiresAt: Date | null;
      }>(
        `select kind, permanent,expires_at as "expiresAt" from user_decoration_items
         where member=$1 and item_id=$2 for update`,
        [id, b.itemId],
      );
      const now = Date.now();
      const items = selected.flatMap((item) => {
        const current = existing.rows.find((row) => row.kind === item.kind);
        const end = current?.expiresAt?.getTime() ?? 0;
        // Set purchases fill missing slots. Renewals are explicit per item.
        if (
          current?.permanent ||
          (b.kind === 'set' && b.plan === 'monthly' && end > now)
        )
          return [];
        return [
          {
            ...item,
            price:
              b.plan === 'permanent' ? item.permanentPrice : item.monthlyPrice,
            expiresAt:
              b.plan === 'monthly'
                ? new Date(Math.max(now, end) + 30 * 86400000)
                : null,
          },
        ];
      });
      const price = items.reduce((total, item) => total + item.price, 0);
      if (b.expectedPrice !== undefined && price !== b.expectedPrice)
        throw new BadRequestException('装扮或价格已变化，请重新确认');
      if (price > coins) throw new BadRequestException('钻石余额不足');
      if (price > 0) {
        await tx.query('update wallets set coins=coins-$2 where user_id=$1', [
          id,
          price,
        ]);
        for (const item of items) {
          await tx.query(
            `insert into user_decoration_items(member,kind,item_id,permanent,expires_at)
             values($1,$2,$3,$4,$5)
             on conflict(member,kind,item_id) do update set permanent=excluded.permanent,
             expires_at=excluded.expires_at,purchased_at=now()`,
            [id, item.kind, item.id, b.plan === 'permanent', item.expiresAt],
          );
        }
        await tx.query(
          `insert into ledger_entries(id,user_id,kind,amount,metadata) values($1,$2,'decoration',$3,$4)`,
          [randomUUID(), id, -price, { ...b, price, items }],
        );
        await emitNotice(tx, {
          event: 'decoration.purchased',
          source: b.clientId ?? randomUUID(),
          recipient: id,
          data: {
            amount: price,
            item: items.map((v) => v.name).join('、'),
            plan: b.plan === 'monthly' ? '30 天' : '永久',
          },
        });
      }
      if (b.equip)
        await tx.query(
          'update users set profile=profile||$2::jsonb where id=$1',
          [id, selection(b.kind, b.itemId)],
        );
      return {
        ok: true,
        coins: coins - price,
        alreadyOwned: !price,
        items,
        item: items[0] ? { ...items[0], plan: b.plan } : undefined,
      };
    });
    if (b.equip) await this.events.friends(id);
    else this.events.send([id], 'sync', 'wallet');
    return receipt;
  }

  @Post('equip')
  async equip(@Actor() id: string, @Body() raw: unknown) {
    const b = parse(equip, raw);
    if (b.itemId > 0) this.flags.require('commerce.decorations.buy', id);
    const kinds = b.kind === 'set' ? slots : [b.kind];
    const result = await this.db.query(
      `update users set profile=profile||$2::jsonb where id=$1 and ($3::int=0 or
        (select count(*) from user_decoration_items where member=$1 and kind=any($4::text[]) and item_id=$3
          and (permanent or expires_at>now()))=cardinality($4::text[]))`,
      [id, selection(b.kind, b.itemId), b.itemId, kinds],
    );
    if (!result.rowCount) throw new BadRequestException('请先购买这件装扮');
    await this.events.friends(id);
    return { ok: true, kind: b.kind, itemId: b.itemId };
  }
}
