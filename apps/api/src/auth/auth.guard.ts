import {
  CanActivate,
  ExecutionContext,
  Injectable,
  UnauthorizedException,
  createParamDecorator,
} from '@nestjs/common';
import type { Request } from 'express';
import { AuthService } from './auth.service';
import type { AuthUser } from './auth.types';

export interface SessionRequest extends Request {
  user: AuthUser;
  token: string;
}
export function bearer(header?: string) {
  if (!header?.startsWith('Bearer ') || !header.slice(7))
    throw new UnauthorizedException('请重新登录');
  return header.slice(7);
}
export const Actor = createParamDecorator(
  (_: unknown, ctx: ExecutionContext) =>
    ctx.switchToHttp().getRequest<SessionRequest>().user.id,
);

@Injectable()
export class AuthGuard implements CanActivate {
  constructor(private readonly auth: AuthService) {}
  async canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest<SessionRequest>();
    request.token = bearer(request.header('authorization'));
    request.user = await this.auth.validate(request.token);
    return true;
  }
}
