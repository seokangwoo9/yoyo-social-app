import { DatabaseService } from '../database/database.service';
import { Optional, OnApplicationBootstrap } from '@nestjs/common';
import {
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import {
  FeatureDefinition,
  FeatureEvaluation,
  FeatureState,
  RestrictionEffect,
  UserRestriction,
} from './feature-flags.types';

const initialDefinitions: FeatureDefinition[] = [
  ...[
    ['social.friends.add', '添加好友'],
    ['social.profile.edit', '编辑资料与装扮'],
    ['social.contacts.follow', '关注用户'],
    ['social.groups.join', '加入群聊'],
    ['social.groups.send', '群聊发言'],
    ['social.groups.invite', '邀请群成员'],
    ['social.chat.media', '发送图片、语音和文件'],
    ['social.chat.calls', '语音和视频通话'],
    ['social.dynamic.comment', '评论与点赞'],
    ['social.search', '查找用户和群'],
    ['social.collections', '收藏消息与动态'],
    ['social.stories.publish', '发布限时动态'],
    ['social.stories.view', '查看限时动态'],
  ].map(([key, name]): FeatureDefinition => ({
    key,
    name,
    description: '允许' + name,
    risk: 'medium',
    defaultState: 'enabled',
    state: 'enabled',
    updatedAt: new Date().toISOString(),
    updatedBy: 'system',
  })),
  {
    key: 'social.chat.direct',
    name: '私聊',
    description: '允许用户发送一对一消息',
    risk: 'medium',
    defaultState: 'enabled',
    state: 'enabled',
    updatedAt: new Date().toISOString(),
    updatedBy: 'system',
  },
  {
    key: 'social.groups.create',
    name: '创建群组',
    description: '允许用户创建群组',
    risk: 'medium',
    defaultState: 'enabled',
    state: 'enabled',
    updatedAt: new Date().toISOString(),
    updatedBy: 'system',
  },
  {
    key: 'social.dynamic.publish',
    name: '发布空间动态',
    description: '允许用户发布空间文字和媒体动态',
    risk: 'high',
    defaultState: 'enabled',
    state: 'enabled',
    updatedAt: new Date().toISOString(),
    updatedBy: 'system',
  },
  {
    key: 'commerce.decorations.buy',
    name: '购买头像框与聊天气泡',
    description: '允许用户购买和使用个人装扮',
    risk: 'high',
    defaultState: 'enabled',
    state: 'enabled',
    updatedAt: new Date().toISOString(),
    updatedBy: 'system',
  },
];

@Injectable()
export class FeatureFlagsService implements OnApplicationBootstrap {
  constructor(@Optional() private readonly db?: DatabaseService) {}
  async onApplicationBootstrap() {
    if (!this.db) return;
    const records = await this.db.query<{
      action: string;
      target: string;
      payload: UserRestriction | FeatureDefinition;
    }>(
      "select distinct on(target) action,target,payload from admin_changes where action in ('state','restrict','remove') order by target,seq desc",
    );
    for (const { action, target, payload } of records.rows) {
      if (
        action === 'state' &&
        'state' in payload &&
        this.definitions.has(target)
      ) {
        const item = this.definitions.get(target)!;
        this.definitions.set(target, {
          ...item,
          state: payload.state,
          updatedAt: payload.updatedAt,
          updatedBy: payload.updatedBy,
        });
      }
      if (
        action === 'restrict' &&
        'featureKey' in payload &&
        this.definitions.has(payload.featureKey)
      )
        this.restrictions.set(target, payload);
    }
  }
  private async record(
    action: string,
    target: string,
    payload: object,
    actor = 'local-admin',
  ) {
    await this.db?.query(
      'insert into admin_changes(action,target,payload,actor) values($1,$2,$3,$4)',
      [action, target, payload, actor],
    );
  }
  private readonly definitions = new Map(
    initialDefinitions.map((definition) => [definition.key, definition]),
  );

  private readonly restrictions = new Map<string, UserRestriction>();

  require(key: string, userId: string) {
    if (!this.evaluate(key, userId).enabled)
      throw new ForbiddenException({
        message:
          '当前账号暂时无法使用「' + this.definitions.get(key)?.name + '」',
        code: 'FEATURE_DISABLED',
        featureKey: key,
      });
  }

  listDefinitions() {
    return Array.from(this.definitions.values()).sort((a, b) =>
      a.key.localeCompare(b.key),
    );
  }

  evaluateForUser(userId: string) {
    const evaluations = this.listDefinitions().map((definition) =>
      this.evaluate(definition.key, userId),
    );

    return {
      subjectId: userId,
      evaluatedAt: new Date().toISOString(),
      flags: evaluations,
    };
  }

  evaluate(key: string, userId: string): FeatureEvaluation {
    const definition = this.definitions.get(key);
    if (!definition) {
      throw new NotFoundException(`Unknown feature flag: ${key}`);
    }

    const activeRestriction = this.getActiveRestriction(userId, key);
    if (activeRestriction) {
      return {
        key,
        enabled: false,
        state: 'disabled',
        reason: 'user_restriction',
        restrictionId: activeRestriction.id,
      };
    }

    const reason =
      definition.state === definition.defaultState
        ? 'default'
        : 'global_override';

    return {
      key,
      enabled: definition.state === 'enabled',
      state: definition.state,
      reason,
    };
  }

  async setGlobalState(
    key: string,
    state: FeatureState,
    updatedBy: string,
    reason = '',
  ) {
    const current = this.definitions.get(key);
    if (!current) {
      throw new NotFoundException(`Unknown feature flag: ${key}`);
    }

    const updated = {
      ...current,
      state,
      updatedAt: new Date().toISOString(),
      updatedBy,
      reason,
    };
    await this.record('state', key, updated, updatedBy);
    this.definitions.set(key, updated);
    return updated;
  }

  listUserRestrictions(userId: string) {
    return Array.from(this.restrictions.values()).filter(
      (restriction) => restriction.userId === userId,
    );
  }

  async addUserRestriction(
    input: {
      userId: string;
      featureKey: string;
      effect: RestrictionEffect;
      reason: string;
      expiresAt?: string | null;
    },
    actor = 'local-admin',
  ) {
    if (!this.definitions.has(input.featureKey)) {
      throw new NotFoundException(`Unknown feature flag: ${input.featureKey}`);
    }

    const restriction: UserRestriction = {
      id: crypto.randomUUID(),
      userId: input.userId,
      featureKey: input.featureKey,
      effect: input.effect,
      reason: input.reason,
      createdAt: new Date().toISOString(),
      expiresAt: input.expiresAt ?? null,
    };
    await this.record('restrict', restriction.id, restriction, actor);
    this.restrictions.set(restriction.id, restriction);
    return restriction;
  }

  async removeUserRestriction(id: string, actor = 'local-admin') {
    const existed = this.restrictions.get(id);
    if (!existed) {
      throw new NotFoundException(`Unknown restriction: ${id}`);
    }
    await this.record('remove', id, existed, actor);
    this.restrictions.delete(id);
    return { id, removed: true };
  }

  private getActiveRestriction(userId: string, featureKey: string) {
    const now = Date.now();
    return Array.from(this.restrictions.values()).find((restriction) => {
      if (
        restriction.userId !== userId ||
        restriction.featureKey !== featureKey
      ) {
        return false;
      }
      return (
        !restriction.expiresAt ||
        new Date(restriction.expiresAt).getTime() > now
      );
    });
  }
}
