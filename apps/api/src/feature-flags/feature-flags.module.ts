import { AdminAccessController } from './admin-access.controller';
import { Module } from '@nestjs/common';
import { DevAdminGuard } from './dev-admin.guard';
import { FeatureFlagsController } from './feature-flags.controller';
import { FeatureFlagsService } from './feature-flags.service';

@Module({
  controllers: [FeatureFlagsController, AdminAccessController],
  providers: [FeatureFlagsService, DevAdminGuard],
  exports: [FeatureFlagsService],
})
export class FeatureFlagsModule {}
