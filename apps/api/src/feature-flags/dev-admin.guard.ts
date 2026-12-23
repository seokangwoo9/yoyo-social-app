import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import type { Request } from 'express';
import { DatabaseService } from '../database/database.service';
import { bearer } from '../auth/auth.guard';
import { z } from 'zod';

export const scope = z.enum([
  'catalog',
  'review',
  'notices',
  'official',
  'features',
  'users',
  'audit',
  'config',
  'points',
  'levels',
]);
type Scope = z.infer<typeof scope>;
export type Admin = {
  id: string;
  name: string;
  role: string;
  scopes: Scope[];
  root: boolean;
  local: boolean;
};
export type AdminRequest = Request & { admin: Admin };

function allowed(r: AdminRequest) {
  const { root, scopes } = r.admin;
  if (root) return true;
  const path = r.path.split('/admin/')[1]?.split('/')[0];
  switch (path) {
    case 'me':
      return true;
    case 'review':
      return (
        scopes.includes('review') ||
        (r.method === 'GET' && scopes.includes('audit'))
      );
    case 'content':
    case 'decorations':
      return scopes.includes('catalog');
    case 'official':
      return scopes.includes('official') || scopes.includes('notices');
    case 'features':
      return (
        scopes.includes('features') ||
        (r.method === 'GET' &&
          (scopes.includes('users') || scopes.includes('audit')))
      );
    case 'users':
      return (
        scopes.includes('users') &&
        (!r.path.endsWith('/level') || scopes.includes('levels'))
      );
    case 'restrictions':
      return scopes.includes('users');
    case 'config':
      return scopes.includes('config');
    case 'points':
      return scopes.includes('points');
    case 'levels':
      return scopes.includes('levels');
    default:
      return false;
  }
}
@Injectable()
export class DevAdminGuard implements CanActivate {
  constructor(private readonly db: DatabaseService) {}
  async canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest<AdminRequest>();
    const supplied = request.header('x-yoyo-admin-key');
    const expected = process.env.YOYO_DEV_ADMIN_KEY ?? 'local-admin-key';
    if (supplied) {
      if (process.env.NODE_ENV === 'production' || supplied !== expected)
        throw new ForbiddenException('管理员凭据无效');
      request.admin = {
        id: 'local-admin',
        name: '管理员',
        role: '超级管理员',
        root: true,
        local: true,
        scopes: scope.options,
      };
    } else {
      const token = bearer(request.header('authorization'));
      const {
        rows: [user],
      } = await this.db.query<{
        id: string;
        name: string;
        role: string | null;
        scopes: Scope[] | null;
      }>(
        `select u.id,u.display_name as name,r.name as role,r.scopes from sessions s
          join users u on u.id=s.user_id left join admin_assignments a on a.member=u.id
          left join admin_roles r on r.id=a.role
          where s.token=$1 and s.expires_at>now() and u.suspended_at is null and not u.official and u.password_hash is not null`,
        [token],
      );
      if (!user) throw new UnauthorizedException('请登录管理员账号');
      const root = user.id === process.env.YOYO_ADMIN_USER_ID;
      if (!user.role && !root)
        throw new ForbiddenException('该账号没有后台权限');
      request.admin = {
        id: user.id,
        name: user.name,
        role: root ? '超级管理员' : user.role!,
        root,
        local: false,
        scopes: root ? scope.options : user.scopes!,
      };
    }
    if (!allowed(request)) throw new ForbiddenException('当前账号没有操作权限');
    request.headers['x-admin-actor'] = request.admin.id;
    return true;
  }
}
