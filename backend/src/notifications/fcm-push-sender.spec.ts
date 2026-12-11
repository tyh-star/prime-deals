import { Logger } from '@nestjs/common';
import type { App } from 'firebase-admin/app';
import type { Messaging, MulticastMessage } from 'firebase-admin/messaging';
import { loadConfig } from '../config/app-config';
import { createPushSender, FcmPushSender, isDeadTokenCode } from './fcm-push-sender';

const quietLogger = { log: jest.fn(), error: jest.fn() } as unknown as Logger;
const baseEnv = { JWT_SECRET: 'unit-test-secret-0123456789' };

describe('isDeadTokenCode', () => {
  it.each([
    ['registration-token-not-registered', true],
    ['messaging/registration-token-not-registered', true],
    ['invalid-registration-token', true],
    ['messaging/invalid-registration-token', true],
    ['server-unavailable', false],
    ['messaging/internal-error', false],
    [undefined, false],
  ])('%s → %s', (code, dead) => {
    expect(isDeadTokenCode(code)).toBe(dead);
  });
});

describe('FcmPushSender', () => {
  function senderWith(
    respond: (m: MulticastMessage) => Array<{ success: boolean; code?: string }>,
  ) {
    const calls: MulticastMessage[] = [];
    const messaging = {
      sendEachForMulticast: jest.fn(async (m: MulticastMessage) => {
        calls.push(m);
        const responses = respond(m).map((r) =>
          r.success
            ? { success: true, messageId: 'id' }
            : { success: false, error: { code: r.code } },
        );
        return {
          responses,
          successCount: responses.filter((r) => r.success).length,
          failureCount: responses.filter((r) => !r.success).length,
        };
      }),
    } as unknown as Messaging;
    return { sender: new FcmPushSender({} as App, messaging), calls };
  }

  const message = { title: 'T', body: 'B', data: { orderId: 'o1' } };

  it('maps each response back to its token and flags dead ones', async () => {
    const { sender, calls } = senderWith(() => [
      { success: true },
      { success: false, code: 'registration-token-not-registered' },
      { success: false, code: 'server-unavailable' },
    ]);

    const results = await sender.send(['a', 'b', 'c'], message);

    expect(results).toEqual([
      { token: 'a', ok: true, unregistered: false, error: undefined },
      { token: 'b', ok: false, unregistered: true, error: 'registration-token-not-registered' },
      { token: 'c', ok: false, unregistered: false, error: 'server-unavailable' },
    ]);
    expect(calls[0]).toMatchObject({
      tokens: ['a', 'b', 'c'],
      notification: { title: 'T', body: 'B' },
      data: { orderId: 'o1' },
    });
  });

  it('splits more than 500 tokens into batches', async () => {
    const { sender, calls } = senderWith((m) => m.tokens.map(() => ({ success: true })));
    const tokens = Array.from({ length: 1201 }, (_, i) => `t${i}`);

    const results = await sender.send(tokens, message);

    expect(calls.map((c) => c.tokens.length)).toEqual([500, 500, 201]);
    expect(results.map((r) => r.token)).toEqual(tokens);
  });
});

describe('createPushSender', () => {
  it('is disabled without credentials', () => {
    const sender = createPushSender(loadConfig(baseEnv), quietLogger);
    expect(sender.enabled).toBe(false);
  });

  it('is disabled, not crashing, with unreadable credentials', () => {
    const sender = createPushSender(
      loadConfig({ ...baseEnv, FIREBASE_CREDENTIALS_FILE: '/no/such/service-account.json' }),
      quietLogger,
    );
    expect(sender.enabled).toBe(false);
  });

  it('is disabled, not crashing, with malformed credentials', () => {
    for (const json of ['not json', '{"type":"service_account"}']) {
      const sender = createPushSender(
        loadConfig({ ...baseEnv, FIREBASE_CREDENTIALS_JSON: json }),
        quietLogger,
      );
      expect(sender.enabled).toBe(false);
    }
  });

  it('a disabled sender sends nothing', async () => {
    const sender = createPushSender(loadConfig(baseEnv), quietLogger);
    await expect(sender.send(['t'], { title: '', body: '', data: {} })).resolves.toEqual([]);
  });
});
