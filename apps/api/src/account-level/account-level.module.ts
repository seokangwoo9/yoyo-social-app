import { Module } from '@nestjs/common';
import { DatabaseModule } from '../database/database.module';
import { AccountLevelService } from './account-level.service';

@Module({
  imports: [DatabaseModule],
  providers: [AccountLevelService],
  exports: [AccountLevelService],
})
export class AccountLevelModule {}
