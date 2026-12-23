import {
  Body,
  Controller,
  Get,
  HttpException,
  Ip,
  Param,
  Post,
  Req,
  UseGuards,
} from '@nestjs/common';
import { z } from 'zod';
import { parse, short, userKey } from '../common';
import { AuthGuard, type SessionRequest } from './auth.guard';
import { AuthService } from './auth.service';

const device = z.string().trim().max(80).default('YOYO');
const password = z.string().min(8, '密码至少 8 位').max(128, '密码最多 128 位');

@Controller('auth')
export class AuthController {
  private attempts = new Map<string, { count: number; until: number }>();
  constructor(private readonly auth: AuthService) {}
  private check(ip: string) {
    const time = Date.now();
    for (const [key, value] of this.attempts)
      if (value.until <= time) this.attempts.delete(key);
    const window = this.attempts.get(ip) ?? { count: 0, until: time + 60000 };
    this.attempts.set(ip, window);
    if (++window.count > 30)
      throw new HttpException('操作过于频繁，请稍后再试', 429);
  }

  @Post('sandbox')
  sandbox(@Ip() ip: string, @Body() raw: unknown) {
    this.check(ip);
    const body = parse(z.object({ id: userKey.optional(), device }), raw);
    return this.auth.sandboxLogin(body.id, body.device);
  }
  @Post('register')
  register(@Ip() ip: string, @Body() raw: unknown) {
    this.check(ip);
    const b = parse(
      z.object({
        email: z.email('请填写正确的邮箱地址').max(254),
        password,
        displayName: short(24),
        device,
      }),
      raw,
    );
    return this.auth.register(b.email, b.password, b.displayName, b.device);
  }
  @Post('login')
  login(@Ip() ip: string, @Body() raw: unknown) {
    this.check(ip);
    const b = parse(z.object({ account: short(254), password, device }), raw);
    return this.auth.login(b.account, b.password, b.device);
  }
  @UseGuards(AuthGuard)
  @Post('password')
  change(@Ip() ip: string, @Req() r: SessionRequest, @Body() raw: unknown) {
    this.check(ip);
    const b = parse(z.object({ oldPassword: password, password }), raw);
    return this.auth.changePassword(
      r.user.id,
      b.oldPassword,
      b.password,
      r.token,
    );
  }
  @UseGuards(AuthGuard)
  @Get('devices')
  devices(@Req() r: SessionRequest) {
    return this.auth.devices(r.user.id, r.token);
  }
  @UseGuards(AuthGuard)
  @Post('devices/:device/revoke')
  revoke(@Req() r: SessionRequest, @Param('device') id: string) {
    return this.auth.revoke(r.user.id, r.token, id);
  }
  @Post('logout')
  @UseGuards(AuthGuard)
  logout(@Req() r: SessionRequest) {
    return this.auth.logout(r.token);
  }
}
