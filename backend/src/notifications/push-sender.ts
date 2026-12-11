/** Injection token for the push transport, so tests can swap in a fake. */
export const PUSH_SENDER = Symbol('PUSH_SENDER');

export interface PushMessage {
  title: string;
  body: string;
  /** Delivered to the app as-is; FCM requires string values. */
  data: Record<string, string>;
}

export interface PushResult {
  token: string;
  ok: boolean;
  /**
   * True when the push service says the token will never work again (app
   * uninstalled, token rotated). The caller deletes such tokens.
   */
  unregistered?: boolean;
  error?: string;
}

export interface PushSender {
  /** False when push is not configured; nothing is sent. */
  readonly enabled: boolean;

  /**
   * Sends one message to many devices. Resolves with one result per token;
   * may reject if the whole request fails (network, credentials).
   */
  send(tokens: string[], message: PushMessage): Promise<PushResult[]>;
}

/** Used when Firebase credentials are not configured. */
export class DisabledPushSender implements PushSender {
  readonly enabled = false;

  async send(): Promise<PushResult[]> {
    return [];
  }
}
