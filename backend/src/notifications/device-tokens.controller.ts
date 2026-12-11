import { Body, Controller, Delete, HttpCode, Param, Post } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { IsIn, IsString, Length } from 'class-validator';
import { AuthUser, CurrentUser } from '../common/auth.decorators';
import { DevicePlatform } from './device-token.entity';
import { NotificationsService } from './notifications.service';

export class RegisterDeviceTokenDto {
  /** FCM registration token from the app. */
  @IsString()
  @Length(1, 4096)
  token: string;

  @IsIn(Object.values(DevicePlatform))
  platform: DevicePlatform;
}

@ApiTags('notifications')
@ApiBearerAuth()
@Controller('users/me/device-tokens')
export class DeviceTokensController {
  constructor(private readonly notifications: NotificationsService) {}

  /** Idempotent: the app calls this after every sign-in and token refresh. */
  @Post()
  @HttpCode(204)
  async register(@CurrentUser() user: AuthUser, @Body() dto: RegisterDeviceTokenDto) {
    await this.notifications.registerToken(user.id, dto.token, dto.platform);
  }

  /** Called on sign-out. Clients must URL-encode the token. */
  @Delete(':token')
  @HttpCode(204)
  async remove(@CurrentUser() user: AuthUser, @Param('token') token: string) {
    await this.notifications.removeToken(user.id, token);
  }
}
