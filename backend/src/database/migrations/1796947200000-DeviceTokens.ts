import { MigrationInterface, QueryRunner } from 'typeorm';

/** FCM registration tokens of the apps a user is signed in to. */
export class DeviceTokens1796947200000 implements MigrationInterface {
  name = 'DeviceTokens1796947200000';

  public async up(q: QueryRunner): Promise<void> {
    await q.query(`CREATE TYPE "device_platform" AS ENUM ('ANDROID', 'IOS', 'WEB')`);
    await q.query(`
      CREATE TABLE "device_tokens" (
        "id"           SERIAL PRIMARY KEY,
        "user_id"      integer           NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "token"        varchar(4096)     NOT NULL,
        "platform"     "device_platform" NOT NULL,
        "created_at"   timestamptz       NOT NULL DEFAULT now(),
        "last_seen_at" timestamptz       NOT NULL DEFAULT now(),
        CONSTRAINT "uq_device_tokens_token" UNIQUE ("token")
      )`);
    await q.query(`CREATE INDEX "idx_device_tokens_user" ON "device_tokens" ("user_id")`);
  }

  public async down(q: QueryRunner): Promise<void> {
    await q.query(`DROP TABLE "device_tokens"`);
    await q.query(`DROP TYPE "device_platform"`);
  }
}
