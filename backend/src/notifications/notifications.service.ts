import { Inject, Injectable, Logger } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { In, Repository } from 'typeorm';
import { Order } from '../orders/order.entity';
import { OrderEvent } from '../orders/order-state-machine';
import { DevicePlatform, DeviceToken } from './device-token.entity';
import { PUSH_SENDER, PushMessage, PushSender } from './push-sender';

/** `A1B2C3D4`, as shown in the apps. */
const shortId = (id: string) => id.slice(0, 8).toUpperCase();

@Injectable()
export class NotificationsService {
  private readonly logger = new Logger(NotificationsService.name);
  private readonly inFlight = new Set<Promise<void>>();

  constructor(
    @InjectRepository(DeviceToken) private readonly tokens: Repository<DeviceToken>,
    @Inject(PUSH_SENDER) private readonly sender: PushSender,
  ) {}

  // -------------------------------------------------------------- tokens

  /**
   * Upsert on the token: a token already registered to another account moves
   * to this one (someone else signed in on that phone), so a device is never
   * notified for two users.
   */
  async registerToken(userId: number, token: string, platform: DevicePlatform): Promise<void> {
    await this.tokens.query(
      `INSERT INTO device_tokens (user_id, token, platform)
       VALUES ($1, $2, $3)
       ON CONFLICT (token)
       DO UPDATE SET user_id = EXCLUDED.user_id,
                     platform = EXCLUDED.platform,
                     last_seen_at = now()`,
      [userId, token, platform],
    );
  }

  /** Only the owner can remove a token; removing an unknown token is a no-op. */
  async removeToken(userId: number, token: string): Promise<void> {
    await this.tokens.delete({ userId, token });
  }

  // ------------------------------------------------------- order events

  /**
   * Call after the order's transaction has committed, never inside it: a push
   * for a change that then rolls back would tell the user something false.
   *
   * Returns immediately. Sending happens in the background and every error is
   * logged and swallowed, so a slow or failing push service can neither delay
   * nor fail the order request.
   */
  orderChanged(order: Order, event: OrderEvent): void {
    const task = this.dispatch(order, event)
      .catch((err: unknown) =>
        this.logger.error(
          `Push for order ${order.id} (${event}) failed: ${err instanceof Error ? err.message : String(err)}`,
        ),
      )
      .finally(() => this.inFlight.delete(task));
    this.inFlight.add(task);
  }

  /** Waits for background sends to finish (shutdown, tests). */
  async drain(): Promise<void> {
    while (this.inFlight.size > 0) await Promise.allSettled([...this.inFlight]);
  }

  private async dispatch(order: Order, event: OrderEvent): Promise<void> {
    if (!this.sender.enabled) return;
    const id = shortId(order.id);
    const data = { type: 'order_status', orderId: order.id, status: order.status };

    switch (event) {
      case OrderEvent.SHIP:
        await this.sendToUser(order.userId, {
          title: 'Your order has shipped',
          body: `Order #${id} is on its way.`,
          data,
        });
        break;

      case OrderEvent.EXPIRE: // cancelled by the payment-timeout worker
        await this.sendToUser(order.userId, {
          title: 'Order cancelled',
          body: `Order #${id} was cancelled because it was not paid in time.`,
          data,
        });
        break;

      case OrderEvent.PAY: {
        // Each seller hears about their own lines only.
        const perSeller = new Map<number, number>();
        for (const item of order.items ?? []) {
          perSeller.set(item.sellerId, (perSeller.get(item.sellerId) ?? 0) + item.quantity);
        }
        for (const [sellerId, quantity] of perSeller) {
          await this.sendToUser(sellerId, {
            title: 'New paid order',
            body: `Order #${id}: ${quantity} ${quantity === 1 ? 'item' : 'items'} to ship.`,
            data,
          });
        }
        break;
      }

      default:
        // CANCEL (by the buyer or an admin) and CONFIRM: the person who acted
        // already knows.
        break;
    }
  }

  /** Sends to every device of a user and forgets tokens FCM reports as dead. */
  async sendToUser(userId: number, message: PushMessage): Promise<void> {
    if (!this.sender.enabled) return;
    const rows = await this.tokens.find({ where: { userId }, select: { token: true } });
    if (rows.length === 0) return;

    const results = await this.sender.send(
      rows.map((r) => r.token),
      message,
    );

    const dead = results.filter((r) => r.unregistered).map((r) => r.token);
    if (dead.length > 0) {
      await this.tokens.delete({ token: In(dead) });
      this.logger.log(`Removed ${dead.length} unregistered device token(s) of user ${userId}`);
    }
    const failed = results.filter((r) => !r.ok && !r.unregistered);
    if (failed.length > 0) {
      this.logger.warn(
        `Push to user ${userId}: ${failed.length} of ${results.length} failed (${failed[0].error ?? 'unknown'})`,
      );
    }
  }
}
