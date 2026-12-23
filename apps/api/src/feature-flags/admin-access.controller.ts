import {
  BadRequestException,
  Body,
  Controller,
  Delete,
  Get,
  Headers,
  Param,
  Patch,
  Post,
  Req,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { one, parse, short, userKey, type Sql } from '../common';
import { assertVersion } from '../social/content-write';
import { DevAdminGuard, scope, type AdminRequest } from './dev-admin.guard';

const input = z
  .object({
    name: short(40),
    scopes: z.array(scope).nonempty().max(scope.options.length),
    version: z.number().int().positive().optional(),
  })
  .strict();
async function log(
  tx: Sql,
  actor: string,
  target: string,
  reason: string,
  data: object = {},
) {
  await tx.query(
    "insert into admin_changes(action,target,actor,payload) values('access',$1,$2,$3)",
    [target, actor, { reason, ...data }],
  );
}
@Controller('admin')
@UseGuards(DevAdminGuard)
export class AdminAccessController {
  constructor(private readonly db: DatabaseService) {}
  @Get('me')
  me(@Req() req: AdminRequest) {
    return req.admin;
  }
  @Get('access')
  async list() {
    const roles = await this.db.query(
      'select id,name,scopes,version from admin_roles order by name',
    );
    const users = await this.db.query(
      'select u.id,u.display_name as name,u.number::text,a.role from admin_assignments a join users u on u.id=a.member order by a.assigned_at desc',
    );
    return { roles: roles.rows, users: users.rows };
  }
  @Post('access/roles')
  create(@Body() raw: unknown, @Headers('x-admin-actor') actor: string) {
    return this.save(undefined, raw, actor);
  }
  @Patch('access/roles/:id')
  update(
    @Param('id') id: string,
    @Body() raw: unknown,
    @Headers('x-admin-actor') actor: string,
  ) {
    return this.save(parse(z.uuid(), id), raw, actor);
  }

  private save(id: string | undefined, raw: unknown, actor: string) {
    const b = parse(input, raw);
    return this.db
      .transaction(async (tx) => {
        if (id) {
          const prior = await one<{ version: number }>(
            tx,
            'select version from admin_roles where id=$1 for update',
            [id],
          );
          assertVersion(prior.version, b.version);
        }
        const role = await tx.query<{ id: string }>(
          id
            ? 'update admin_roles set name=$1,scopes=$2,version=version+1 where id=$3 returning id'
            : 'insert into admin_roles(name,scopes) values($1,$2) returning id',
          [b.name, [...new Set(b.scopes)], ...(id ? [id] : [])],
        );
        await log(
          tx,
          actor,
          role.rows[0].id,
          (id ? '修改角色 ' : '新建角色 ') + b.name,
          { scopes: b.scopes },
        );
        return role.rows[0];
      })
      .catch((err: unknown) => {
        if (
          err &&
          typeof err === 'object' &&
          'code' in err &&
          err.code === '23505'
        )
          throw new BadRequestException('角色名称已存在');
        throw err;
      });
  }
  @Delete('access/roles/:id')
  remove(@Param('id') id: string, @Headers('x-admin-actor') actor: string) {
    return this.db.transaction(async (tx) => {
      const role = await one<{ name: string }>(
        tx,
        'select name from admin_roles where id=$1 for update',
        [parse(z.uuid(), id)],
      );
      if (
        (
          await tx.query(
            'select 1 from admin_assignments where role=$1 limit 1',
            [id],
          )
        ).rowCount
      )
        throw new BadRequestException('请先移除或调整该角色的成员');
      await tx.query('delete from admin_roles where id=$1', [id]);
      await log(tx, actor, id, '移除角色 ' + role.name);
      return { ok: true };
    });
  }
  @Post('access/users')
  assign(@Body() raw: unknown, @Headers('x-admin-actor') actor: string) {
    const b = parse(z.object({ account: userKey, role: z.uuid() }), raw);
    return this.db.transaction(async (tx) => {
      const user = await one(
        tx,
        `select id from users where (id=$1 or number::text=$1) and password_hash is not null
        and not official and suspended_at is null`,
        [b.account],
        '找不到该注册账号',
      );
      if (user.id === actor || user.id === process.env.YOYO_ADMIN_USER_ID)
        throw new BadRequestException('超级管理员无需分配角色');
      const role = await one<{ name: string }>(
        tx,
        'select name from admin_roles where id=$1 for share',
        [b.role],
      );
      await tx.query(
        'insert into admin_assignments(member,role) values($1,$2) on conflict(member) do update set role=excluded.role,assigned_at=now()',
        [user.id, b.role],
      );
      await log(tx, actor, user.id, '授权 ' + role.name);
      return { ok: true };
    });
  }
  @Delete('access/users/:id')
  revoke(@Param('id') id: string, @Headers('x-admin-actor') actor: string) {
    return this.db.transaction(async (tx) => {
      await one(
        tx,
        'delete from admin_assignments where member=$1 returning member as id',
        [parse(userKey, id)],
      );
      await log(tx, actor, id, '撤销后台权限');
      return { ok: true };
    });
  }
}
