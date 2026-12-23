import { z } from 'zod';
import { DatabaseService } from '../database/database.service';
import { one, parse, short, userKey } from '../common';
import {
  Body,
  Controller,
  Delete,
  Get,
  Headers,
  Param,
  Post,
  Query,
  UseGuards,
} from '@nestjs/common';
import { DevAdminGuard } from './dev-admin.guard';
import { FeatureFlagsService } from './feature-flags.service';
import { FeatureState, RestrictionEffect } from './feature-flags.types';

@Controller()
export class FeatureFlagsController {
  constructor(
    private readonly featureFlagsService: FeatureFlagsService,
    private readonly db: DatabaseService,
  ) {}

  private account(key: string) {
    return one<{ id: string; name: string; number: string }>(
      this.db,
      'select id,display_name as name,number::text from users where (id=$1 or number::text=$1) and not official',
      [parse(userKey, key)],
      '没有找到该账号',
    );
  }

  @Get('features')
  getFeatures(@Query('userId') userId = 'anonymous') {
    return this.featureFlagsService.evaluateForUser(userId);
  }

  @Get('features/:key')
  getFeature(@Param('key') key: string, @Query('userId') userId = 'anonymous') {
    return this.featureFlagsService.evaluate(key, userId);
  }

  @Get('admin/features')
  @UseGuards(DevAdminGuard)
  listFeatures() {
    return { data: this.featureFlagsService.listDefinitions() };
  }

  @Post('admin/features/:key/state')
  @UseGuards(DevAdminGuard)
  updateFeatureState(
    @Param('key') key: string,
    @Body() body: { state: FeatureState; reason?: string },
    @Headers('x-admin-actor') actor = 'local-admin',
  ) {
    const validated = parse(
      z.object({
        state: z.enum(['enabled', 'disabled']),
        reason: short(240).optional(),
      }),
      body,
    );
    return this.featureFlagsService.setGlobalState(
      key,
      validated.state,
      parse(short(80), actor),
      validated.reason ?? '',
    );
  }

  @Get('admin/users/:userId/restrictions')
  @UseGuards(DevAdminGuard)
  async listRestrictions(@Param('userId') userId: string) {
    const user = await this.account(userId);
    return {
      user,
      data: this.featureFlagsService.listUserRestrictions(user.id),
    };
  }

  @Post('admin/users/:userId/restrictions')
  @UseGuards(DevAdminGuard)
  async addRestriction(
    @Param('userId') userId: string,
    @Headers('x-admin-actor') actor: string,
    @Body()
    body: {
      featureKey: string;
      effect: RestrictionEffect;
      reason: string;
      expiresAt?: string | null;
    },
  ) {
    const validated = parse(
      z.object({
        featureKey: short(80),
        effect: z.literal('deny'),
        reason: short(240),
        expiresAt: z.iso.datetime().nullable().optional(),
      }),
      body,
    );
    return this.featureFlagsService.addUserRestriction(
      {
        userId: (await this.account(userId)).id,
        ...validated,
      },
      actor,
    );
  }

  @Delete('admin/restrictions/:id')
  @UseGuards(DevAdminGuard)
  removeRestriction(
    @Param('id') id: string,
    @Headers('x-admin-actor') actor: string,
  ) {
    return this.featureFlagsService.removeUserRestriction(id, actor);
  }
}
