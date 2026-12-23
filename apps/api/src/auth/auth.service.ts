import { emitNotice } from '../social/notice-engine';
import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { randomBytes, randomUUID, scrypt, timingSafeEqual } from 'node:crypto';
import {
  DatabaseService,
  sandbox,
  pointsEnabled,
} from '../database/database.service';
import { AuthUser } from './auth.types';
import { AccountLevelService } from '../account-level/account-level.service';

type Profile = {
  id: string;
  display_name: string;
  avatar_asset: string;
  bio: string;
  account_level: number;
};
const fields = 'u.id,u.display_name,u.avatar_asset,u.bio,u.account_level';

function derive(password: string, salt: string) {
  return new Promise<Buffer>((resolve, reject) =>
    scrypt(
      password,
      salt,
      64,
      { N: 32768, r: 8, p: 3, maxmem: 64 * 1024 * 1024 },
      (error, key) => (error ? reject(error) : resolve(key)),
    ),
  );
}

@Injectable()
export class AuthService {
  constructor(
    private readonly db: DatabaseService,
    private readonly levels: AccountLevelService,
  ) {}
  async sandboxLogin(id = 'demo-user-001', device = '沙盒') {
    if (!sandbox) throw new ForbiddenException('沙盒未启用');
    const user = await this.db.query<Profile>(
      `select ${fields} from users u where u.id=$1 and not u.official and u.password_hash is null and u.suspended_at is null`,
      [id],
    );
    if (!user.rowCount) throw new BadRequestException('请选择现有的体验账号');
    return this.issue(user.rows[0], device);
  }

  async register(
    email: string,
    password: string,
    displayName: string,
    device: string,
  ) {
    const salt = randomBytes(16).toString('hex');
    const hash = (await derive(password, salt)).toString('hex');
    const profile = await this.db.transaction(async (tx) => {
      const result = await tx.query<Profile>(
        `insert into users as u (id,email,password_hash,display_name,avatar_asset) values ($1,$2,$3,$4,
          (select code from content_items where kind='face' and status='published' order by rank,id limit 1))
 on conflict do nothing returning ${fields}`,
        [randomUUID(), email.toLowerCase(), salt + ':' + hash, displayName],
      );
      if (!result.rowCount) throw new ConflictException('这个邮箱已注册');
      const user = result.rows[0];
      const wallet = await tx.query<{ coins: number }>(
        'insert into wallets(user_id,coins) select $1,case when $2 then signup_points else 0 end from operation_settings returning coins',
        [user.id, pointsEnabled],
      );
      if (wallet.rows[0].coins > 0)
        await tx.query(
          "insert into ledger_entries(id,user_id,kind,amount) values($1,$2,'signup',$3)",
          [randomUUID(), user.id, wallet.rows[0].coins],
        );
      await emitNotice(tx, {
        event: 'user.registered',
        recipient: user.id,
        source: user.id,
        data: { amount: wallet.rows[0].coins },
      });
      return user;
    });
    return this.issue(profile, device);
  }

  async login(account: string, password: string, device: string) {
    const result = await this.db.query<Profile & { password_hash: string }>(
      `select ${fields},u.password_hash from users u where
 (u.number::text=$1 or lower(u.email)=$1) and not u.official and u.password_hash is not null and u.suspended_at is null`,
      [account.toLowerCase()],
    );
    const entry = result.rows[0];
    const [salt, hash] = entry?.password_hash.split(':') ?? ['not-a-user', ''];
    const candidate = await derive(password, salt);
    if (!entry || !timingSafeEqual(candidate, Buffer.from(hash, 'hex')))
      throw new UnauthorizedException('账号或密码错误');
    return this.issue(entry, device);
  }

  async changePassword(
    id: string,
    oldPassword: string,
    password: string,
    token: string,
  ) {
    const {
      rows: [account],
    } = await this.db.query<{ password_hash: string | null }>(
      'select password_hash from users where id=$1',
      [id],
    );
    if (!account?.password_hash)
      throw new ForbiddenException('体验账号不支持修改密码');
    const [salt, hash] = account.password_hash.split(':');
    if (
      !timingSafeEqual(
        await derive(oldPassword, salt),
        Buffer.from(hash, 'hex'),
      )
    )
      throw new BadRequestException('原密码错误');
    const nextSalt = randomBytes(16).toString('hex');
    const nextHash = (await derive(password, nextSalt)).toString('hex');
    await this.db.transaction(async (tx) => {
      const updated = await tx.query(
        'update users set password_hash=$2 where id=$1 and password_hash=$3',
        [id, nextSalt + ':' + nextHash, account.password_hash],
      );
      if (!updated.rowCount) throw new ConflictException('请重新登录后重试');
      await tx.query('delete from sessions where user_id=$1 and token<>$2', [
        id,
        token,
      ]);
    });
    return { ok: true };
  }

  private async issue(user: Profile, device: string) {
    const token = randomBytes(32).toString('base64url');
    const current = await this.db.transaction(async (tx) => {
      await this.levels.award(tx, {
        eventId: `login:${user.id}:${new Date().toISOString().slice(0, 10)}`,
        userId: user.id,
        source: 'daily.login',
        metadata: { device },
      });
      await tx.query(
        `insert into sessions(token,user_id,device,expires_at) values($1,$2,$3,now()+interval '30 days')`,
        [token, user.id, device],
      );
      return tx.query<Profile>(`select ${fields} from users u where u.id=$1`, [
        user.id,
      ]);
    });
    return { token, user: this.toUser(current.rows[0] ?? user), sandbox };
  }

  async validate(token: string): Promise<AuthUser> {
    const result = await this.db.query<Profile>(
      `select ${fields} from sessions s join users u on u.id=s.user_id where
 s.token=$1 and s.expires_at>now() and not u.official and u.suspended_at is null and ($2 or u.password_hash is not null)`,
      [token, sandbox],
    );
    if (!result.rowCount)
      throw new UnauthorizedException('登录已过期，请重新登录');
    return this.toUser(result.rows[0]);
  }
  async logout(token: string) {
    await this.db.query('delete from sessions where token=$1', [token]);
    return { ok: true };
  }
  async devices(id: string, token: string) {
    const result = await this.db.query<{ id: string }>(
      `select id,device,created_at as "createdAt",last_used as "lastUsed", token=$2 as current
 from sessions where user_id=$1 and expires_at>now() order by current desc,last_used desc limit 100`,
      [id, token],
    );
    return { data: result.rows };
  }
  async revoke(id: string, token: string, device: string) {
    const result = await this.db.query(
      'delete from sessions where user_id=$1 and token<>$2 and id::text=$3',
      [id, token, device],
    );
    if (!result.rowCount) throw new BadRequestException('设备已下线');
    return { ok: true };
  }

  private toUser(row: Profile): AuthUser {
    return {
      id: row.id,
      displayName: row.display_name,
      avatarAsset: row.avatar_asset,
      bio: row.bio,
      accountLevel: row.account_level,
    };
  }
}
