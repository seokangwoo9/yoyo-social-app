import { Module } from '@nestjs/common';
import { AppController } from './app.controller';
import { AppService } from './app.service';
import { FeatureFlagsModule } from './feature-flags/feature-flags.module';
import { DatabaseModule } from './database/database.module';
import { AuthModule } from './auth/auth.module';
import { SocialModule } from './social/social.module';

@Module({
  imports: [DatabaseModule, FeatureFlagsModule, AuthModule, SocialModule],
  controllers: [AppController],
  providers: [AppService],
})
export class AppModule {}
