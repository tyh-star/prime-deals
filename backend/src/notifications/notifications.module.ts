import { Inject, Module, OnApplicationShutdown } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { APP_CONFIG, AppConfig } from '../config/app-config';
import { DeviceToken } from './device-token.entity';
import { DeviceTokensController } from './device-tokens.controller';
import { createPushSender, FcmPushSender } from './fcm-push-sender';
import { NotificationsService } from './notifications.service';
import { PUSH_SENDER, PushSender } from './push-sender';

@Module({
  imports: [TypeOrmModule.forFeature([DeviceToken])],
  controllers: [DeviceTokensController],
  providers: [
    NotificationsService,
    {
      provide: PUSH_SENDER,
      inject: [APP_CONFIG],
      useFactory: (cfg: AppConfig) => createPushSender(cfg),
    },
  ],
  exports: [NotificationsService],
})
export class NotificationsModule implements OnApplicationShutdown {
  constructor(
    private readonly notifications: NotificationsService,
    @Inject(PUSH_SENDER) private readonly sender: PushSender,
  ) {}

  async onApplicationShutdown(): Promise<void> {
    await this.notifications.drain();
    if (this.sender instanceof FcmPushSender) await this.sender.close();
  }
}
