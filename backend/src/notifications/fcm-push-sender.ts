import { Logger } from '@nestjs/common';
import { readFileSync } from 'node:fs';
import { App, cert, deleteApp, initializeApp, ServiceAccount } from 'firebase-admin/app';
import { getMessaging, Messaging } from 'firebase-admin/messaging';
import { AppConfig } from '../config/app-config';
import { DisabledPushSender, PushMessage, PushResult, PushSender } from './push-sender';

/** FCM accepts at most 500 tokens per multicast request. */
const FCM_BATCH = 500;

/**
 * FCM error codes meaning "this token is dead, stop using it". firebase-admin
 * 14 reports them bare; older versions prefixed `messaging/`.
 */
const DEAD_TOKEN_CODES = new Set([
  'registration-token-not-registered',
  'invalid-registration-token',
]);

export function isDeadTokenCode(code: string | undefined): boolean {
  return code !== undefined && DEAD_TOKEN_CODES.has(code.replace(/^messaging\//, ''));
}

export class FcmPushSender implements PushSender {
  readonly enabled = true;

  constructor(
    private readonly app: App,
    private readonly messaging: Messaging = getMessaging(app),
  ) {}

  async send(tokens: string[], message: PushMessage): Promise<PushResult[]> {
    const results: PushResult[] = [];
    for (let i = 0; i < tokens.length; i += FCM_BATCH) {
      const batch = tokens.slice(i, i + FCM_BATCH);
      const res = await this.messaging.sendEachForMulticast({
        tokens: batch,
        notification: { title: message.title, body: message.body },
        data: message.data,
        android: { priority: 'high', notification: { channelId: 'orders' } },
        apns: { payload: { aps: { sound: 'default' } } },
      });
      res.responses.forEach((r, j) => {
        const code = r.error?.code;
        results.push({
          token: batch[j],
          ok: r.success,
          unregistered: isDeadTokenCode(code),
          error: code,
        });
      });
    }
    return results;
  }

  close(): Promise<void> {
    return deleteApp(this.app);
  }
}

/**
 * Builds the sender from configuration. Push is optional infrastructure: with
 * no credentials, or broken ones, the app still starts and simply sends
 * nothing (see docs/DESIGN.md).
 */
export function createPushSender(cfg: AppConfig, logger = new Logger('Push')): PushSender {
  let raw: string | undefined;
  try {
    raw =
      cfg.firebaseCredentialsJson ??
      (cfg.firebaseCredentialsFile ? readFileSync(cfg.firebaseCredentialsFile, 'utf8') : undefined);
  } catch (err) {
    logger.error(
      `Push disabled: cannot read FIREBASE_CREDENTIALS_FILE (${(err as Error).message})`,
    );
    return new DisabledPushSender();
  }
  if (!raw) {
    logger.log('Push notifications disabled: no Firebase credentials configured');
    return new DisabledPushSender();
  }
  try {
    const account = JSON.parse(raw) as ServiceAccount;
    const app = initializeApp({ credential: cert(account) }, `prime-deals-${Date.now()}`);
    logger.log('Push notifications enabled (Firebase Cloud Messaging)');
    return new FcmPushSender(app);
  } catch (err) {
    logger.error(`Push disabled: invalid Firebase credentials (${(err as Error).message})`);
    return new DisabledPushSender();
  }
}
