import { AdminUsersController } from './admin-users.controller';
import { NoticeMediaController, NoticeImages } from './notice-images';
import { NoticeRulesController } from './notice-rules.controller';
import { OperationsController } from './operations.controller';
import { ContentController } from './decoration-assets.controller';
import { ContentStorage } from './decoration-storage';
import { AdminDecorationsController } from './admin-decorations.controller';
import { AdminContentController } from './admin-content.controller';
import { ReviewController } from './review.controller';
import { CallsController } from './calls.controller';
import { RtcService } from './rtc.service';
import { FeedController } from './feed.controller';
import { MediaController } from './media.controller';
import { GroupsController } from './groups.controller';
import { MessagesController } from './messages.controller';
import { ContactsController } from './contacts.controller';
import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { FeatureFlagsModule } from '../feature-flags/feature-flags.module';
import { SocialController } from './social.controller';
import { EventsService } from './events.service';
import { DecorationsController } from './decorations.controller';
import { OfficialController } from './official.controller';
import { StoriesController } from './stories.controller';
import { AccountLevelModule } from '../account-level/account-level.module';
import { AccountLevelController } from './account-level.controller';

@Module({
  imports: [AuthModule, FeatureFlagsModule, AccountLevelModule],
  controllers: [
    ReviewController,
    OperationsController,
    AdminUsersController,
    CallsController,
    FeedController,
    MediaController,
    GroupsController,
    MessagesController,
    ContactsController,
    SocialController,
    DecorationsController,
    ContentController,
    AdminDecorationsController,
    AdminContentController,
    OfficialController,
    StoriesController,
    NoticeMediaController,
    NoticeRulesController,
    AccountLevelController,
  ],
  providers: [RtcService, EventsService, ContentStorage, NoticeImages],
})
export class SocialModule {}
