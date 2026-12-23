import {
  Controller,
  Get,
  Post,
  Body,
  Req,
  Headers,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import {
  DevAdminGuard,
  type AdminRequest,
} from '../feature-flags/dev-admin.guard';
import { one, parse, short } from '../common';

@Controller('admin/review')
@UseGuards(DevAdminGuard)
export class ReviewController {
  constructor(private db: DatabaseService) {}

  @Get()
  async list(@Req() request: AdminRequest) {
    const [reports, history, log] = await Promise.all([
      this.db.query(
        `select p.id,p.author,p.target,p.kind,p.body,p.state,p.created_at as time,p.resolved_at as "resolvedAt" from reports p where p.state='pending' order by p.created_at limit 100`,
      ),
      this.db.query(
        `select p.id,p.author,p.target,p.kind,p.body,p.state,p.created_at as time,p.resolved_at as "resolvedAt" from reports p where p.state<>'pending' order by p.resolved_at desc nulls last,p.created_at desc limit 200`,
      ),
      this.db.query(
        `select seq,action,target,actor,created_at as time,payload->>'reason' as reason,
         payload->>'state' as state,payload->>'featureKey' as "featureKey" from admin_changes order by seq desc limit 150`,
      ),
    ]);
    const scopes = request.admin.scopes;
    return {
      reports: scopes.includes('review') ? reports.rows : [],
      reportHistory: scopes.includes('review') ? history.rows : [],
      log: scopes.includes('audit') ? log.rows : [],
    };
  }

  @Post()
  async update(@Body() raw: unknown, @Headers('x-admin-actor') actor: string) {
    const b = parse(
      z.object({
        action: z.enum(['dismiss', 'resolve']),
        target: short(200),
        reason: short(300),
      }),
      raw,
    );
    await this.db.transaction(async (tx) => {
      await one(
        tx,
        "update reports set state=$2,resolved_at=now() where id=$1 and state='pending' returning id",
        [b.target, b.action],
      );
      await tx.query(
        'insert into admin_changes(action,target,payload,actor) values($1,$2,$3,$4)',
        [b.action, b.target, { reason: b.reason }, actor],
      );
    });
    return { ok: true };
  }
}
