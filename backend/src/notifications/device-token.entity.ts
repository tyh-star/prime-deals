import { Column, CreateDateColumn, Entity, Index, PrimaryGeneratedColumn, Unique } from 'typeorm';

export enum DevicePlatform {
  ANDROID = 'ANDROID',
  IOS = 'IOS',
  WEB = 'WEB',
}

/**
 * One row per app installation. A token identifies a device, not a person, so
 * it is UNIQUE: when someone else signs in on the same phone, the row moves to
 * the new user instead of notifying both.
 */
@Entity({ name: 'device_tokens' })
@Unique('uq_device_tokens_token', ['token'])
@Index('idx_device_tokens_user', ['userId'])
export class DeviceToken {
  @PrimaryGeneratedColumn()
  id: number;

  @Column({ name: 'user_id', type: 'int' })
  userId: number;

  @Column({ type: 'varchar', length: 4096 })
  token: string;

  @Column({ type: 'enum', enum: DevicePlatform, enumName: 'device_platform' })
  platform: DevicePlatform;

  @CreateDateColumn({ name: 'created_at', type: 'timestamptz' })
  createdAt: Date;

  /** Refreshed each time the app registers the token again (every sign-in / launch). */
  @Column({ name: 'last_seen_at', type: 'timestamptz', default: () => 'now()' })
  lastSeenAt: Date;
}
