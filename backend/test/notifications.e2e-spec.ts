import { randomUUID } from 'node:crypto';
import { NotificationsService } from '../src/notifications/notifications.service';
import { PUSH_SENDER, PushMessage, PushResult, PushSender } from '../src/notifications/push-sender';
import { OrderTimeoutWorker } from '../src/orders/order-timeout.worker';
import {
  approvedProduct,
  bearer,
  createTestApp,
  loginAdmin,
  placeOrder,
  register,
  TestContext,
} from './helpers';

/** Records every send instead of calling Firebase. */
class FakePushSender implements PushSender {
  readonly enabled = true;
  calls: Array<{ tokens: string[]; message: PushMessage }> = [];
  /** When set, every send rejects, like an FCM outage or bad credentials. */
  failWith?: Error;
  /** Tokens FCM would report as unregistered (app uninstalled). */
  dead = new Set<string>();

  async send(tokens: string[], message: PushMessage): Promise<PushResult[]> {
    this.calls.push({ tokens: [...tokens].sort(), message });
    if (this.failWith) throw this.failWith;
    return tokens.map((token) =>
      this.dead.has(token)
        ? { token, ok: false, unregistered: true, error: 'registration-token-not-registered' }
        : { token, ok: true },
    );
  }

  reset() {
    this.calls = [];
    this.failWith = undefined;
    this.dead.clear();
  }
}

describe('Push notifications (e2e)', () => {
  let ctx: TestContext;
  const push = new FakePushSender();
  let admin: string;

  beforeAll(async () => {
    ctx = await createTestApp({}, (b) => b.overrideProvider(PUSH_SENDER).useValue(push));
    admin = await loginAdmin(ctx);
  });
  afterAll(() => ctx.close());
  beforeEach(() => push.reset());

  /** Background sends finish before assertions. */
  const settled = () => ctx.app.get(NotificationsService).drain();

  const tokenFor = (label: string) => `fcm-${label}-${randomUUID()}`;

  async function addDevice(userToken: string, token: string, platform = 'ANDROID') {
    await ctx
      .http()
      .post('/api/users/me/device-tokens')
      .set(bearer(userToken))
      .send({ token, platform })
      .expect(204);
  }

  async function tokensOf(userId: number): Promise<string[]> {
    const rows: Array<{ token: string }> = await ctx.ds.query(
      'SELECT token FROM device_tokens WHERE user_id = $1 ORDER BY token',
      [userId],
    );
    return rows.map((r) => r.token);
  }

  /** A paid order of one product from `seller`, ready to ship. */
  async function paidOrder(buyer: { token: string }, seller: { token: string }) {
    const p = await approvedProduct(ctx, seller.token, admin);
    const res = await placeOrder(ctx, buyer.token, [{ productId: p, quantity: 1 }]).expect(201);
    await ctx.http().post(`/api/orders/${res.body.id}/pay`).set(bearer(buyer.token)).expect(200);
    await settled();
    push.reset();
    return res.body.id as string;
  }

  describe('device token endpoints', () => {
    it('registers, re-registers idempotently, and deletes', async () => {
      const user = await register(ctx, 'BUYER');
      const token = tokenFor('a');

      await addDevice(user.token, token);
      await addDevice(user.token, token, 'ANDROID'); // every launch re-registers
      expect(await tokensOf(user.id)).toEqual([token]);

      await ctx
        .http()
        .delete(`/api/users/me/device-tokens/${encodeURIComponent(token)}`)
        .set(bearer(user.token))
        .expect(204);
      expect(await tokensOf(user.id)).toEqual([]);
    });

    it('moves a token to whoever signs in on that device next', async () => {
      const first = await register(ctx, 'BUYER');
      const second = await register(ctx, 'BUYER');
      const token = tokenFor('shared-phone');

      await addDevice(first.token, token);
      await addDevice(second.token, token);

      expect(await tokensOf(first.id)).toEqual([]);
      expect(await tokensOf(second.id)).toEqual([token]);
    });

    it("cannot delete someone else's token", async () => {
      const owner = await register(ctx, 'BUYER');
      const other = await register(ctx, 'BUYER');
      const token = tokenFor('owned');
      await addDevice(owner.token, token);

      await ctx
        .http()
        .delete(`/api/users/me/device-tokens/${encodeURIComponent(token)}`)
        .set(bearer(other.token))
        .expect(204);

      expect(await tokensOf(owner.id)).toEqual([token]);
    });

    it('requires sign-in and validates the body', async () => {
      await ctx
        .http()
        .post('/api/users/me/device-tokens')
        .send({ token: 't', platform: 'ANDROID' })
        .expect(401);
      const user = await register(ctx, 'BUYER');
      await ctx
        .http()
        .post('/api/users/me/device-tokens')
        .set(bearer(user.token))
        .send({ token: 't', platform: 'NOKIA' })
        .expect(400);
      await ctx
        .http()
        .post('/api/users/me/device-tokens')
        .set(bearer(user.token))
        .send({ platform: 'IOS' })
        .expect(400);
    });
  });

  describe('order events', () => {
    it('SHIPPED: notifies every device of the buyer, and only the buyer', async () => {
      const buyer = await register(ctx, 'BUYER');
      const seller = await register(ctx, 'SELLER');
      const phone = tokenFor('phone');
      const tablet = tokenFor('tablet');
      await addDevice(buyer.token, phone);
      await addDevice(buyer.token, tablet, 'IOS');
      await addDevice(seller.token, tokenFor('seller'));
      const id = await paidOrder(buyer, seller);

      await ctx.http().post(`/api/orders/${id}/ship`).set(bearer(seller.token)).expect(200);
      await settled();

      expect(push.calls).toHaveLength(1);
      expect(push.calls[0].tokens).toEqual([phone, tablet].sort());
      expect(push.calls[0].message).toEqual({
        title: 'Your order has shipped',
        body: `Order #${id.slice(0, 8).toUpperCase()} is on its way.`,
        data: { type: 'order_status', orderId: id, status: 'SHIPPED' },
      });
    });

    it('PAID: notifies each seller about their own items, not the buyer', async () => {
      const buyer = await register(ctx, 'BUYER');
      const sellerA = await register(ctx, 'SELLER');
      const sellerB = await register(ctx, 'SELLER');
      const buyerDevice = tokenFor('buyer');
      const deviceA = tokenFor('seller-a');
      const deviceB = tokenFor('seller-b');
      await addDevice(buyer.token, buyerDevice);
      await addDevice(sellerA.token, deviceA);
      await addDevice(sellerB.token, deviceB);
      const a1 = await approvedProduct(ctx, sellerA.token, admin);
      const a2 = await approvedProduct(ctx, sellerA.token, admin);
      const b1 = await approvedProduct(ctx, sellerB.token, admin);
      const order = await placeOrder(ctx, buyer.token, [
        { productId: a1, quantity: 2 },
        { productId: a2, quantity: 1 },
        { productId: b1, quantity: 1 },
      ]).expect(201);
      await settled();
      expect(push.calls).toEqual([]); // placing an order notifies no one

      await ctx
        .http()
        .post(`/api/orders/${order.body.id}/pay`)
        .set(bearer(buyer.token))
        .expect(200);
      await settled();

      const byDevice = new Map(push.calls.map((c) => [c.tokens.join(), c.message]));
      expect([...byDevice.keys()].sort()).toEqual([deviceA, deviceB].sort());
      expect(byDevice.get(deviceA)?.body).toMatch(/3 items to ship\.$/);
      expect(byDevice.get(deviceB)?.body).toMatch(/1 item to ship\.$/);
      expect(byDevice.get(deviceA)?.data).toEqual({
        type: 'order_status',
        orderId: order.body.id,
        status: 'PAID',
      });
    });

    it('CANCELLED by the timeout worker: notifies the buyer', async () => {
      const buyer = await register(ctx, 'BUYER');
      const seller = await register(ctx, 'SELLER');
      const device = tokenFor('buyer');
      await addDevice(buyer.token, device);
      const p = await approvedProduct(ctx, seller.token, admin);
      const res = await placeOrder(ctx, buyer.token, [{ productId: p, quantity: 1 }]).expect(201);
      await ctx.ds.query(
        `UPDATE orders SET expires_at = now() - interval '1 second' WHERE id = $1`,
        [res.body.id],
      );

      await ctx.app.get(OrderTimeoutWorker).sweep();
      await settled();

      expect(push.calls).toHaveLength(1);
      expect(push.calls[0].tokens).toEqual([device]);
      expect(push.calls[0].message.title).toBe('Order cancelled');
      expect(push.calls[0].message.data.status).toBe('CANCELLED');
    });

    it('a cancel by the buyer themselves sends nothing', async () => {
      const buyer = await register(ctx, 'BUYER');
      const seller = await register(ctx, 'SELLER');
      await addDevice(buyer.token, tokenFor('buyer'));
      const p = await approvedProduct(ctx, seller.token, admin);
      const res = await placeOrder(ctx, buyer.token, [{ productId: p, quantity: 1 }]).expect(201);

      await ctx
        .http()
        .post(`/api/orders/${res.body.id}/cancel`)
        .set(bearer(buyer.token))
        .send({})
        .expect(200);
      await settled();

      expect(push.calls).toEqual([]);
    });

    it('nothing is sent for a transition that did not commit', async () => {
      const buyer = await register(ctx, 'BUYER');
      const seller = await register(ctx, 'SELLER');
      await addDevice(buyer.token, tokenFor('buyer'));
      const id = await paidOrder(buyer, seller);

      await ctx.http().post(`/api/orders/${id}/ship`).set(bearer(seller.token)).expect(200);
      await ctx.http().post(`/api/orders/${id}/ship`).set(bearer(seller.token)).expect(409);
      await settled();

      expect(push.calls).toHaveLength(1);
    });

    it('a user without devices costs no push call', async () => {
      const buyer = await register(ctx, 'BUYER');
      const seller = await register(ctx, 'SELLER');
      const id = await paidOrder(buyer, seller);

      await ctx.http().post(`/api/orders/${id}/ship`).set(bearer(seller.token)).expect(200);
      await settled();

      expect(push.calls).toEqual([]);
    });
  });

  describe('degrades instead of failing', () => {
    it('a sender that throws does not fail or roll back the order', async () => {
      const buyer = await register(ctx, 'BUYER');
      const seller = await register(ctx, 'SELLER');
      await addDevice(buyer.token, tokenFor('buyer'));
      const id = await paidOrder(buyer, seller);
      push.failWith = new Error('FCM unavailable');

      const res = await ctx
        .http()
        .post(`/api/orders/${id}/ship`)
        .set(bearer(seller.token))
        .expect(200);
      await settled();

      expect(res.body.status).toBe('SHIPPED');
      expect(push.calls).toHaveLength(1); // it was attempted
      const order = await ctx.http().get(`/api/orders/${id}`).set(bearer(buyer.token)).expect(200);
      expect(order.body.status).toBe('SHIPPED');
      expect(order.body.actions).toEqual(['CONFIRM']);

      // And the app keeps working afterwards.
      push.failWith = undefined;
      await ctx.http().post(`/api/orders/${id}/confirm`).set(bearer(buyer.token)).expect(200);
    });

    it('a sender that throws on PAY still lets the buyer pay', async () => {
      const buyer = await register(ctx, 'BUYER');
      const seller = await register(ctx, 'SELLER');
      await addDevice(seller.token, tokenFor('seller'));
      const p = await approvedProduct(ctx, seller.token, admin);
      const res = await placeOrder(ctx, buyer.token, [{ productId: p, quantity: 1 }]).expect(201);
      push.failWith = new Error('invalid credentials');

      const paid = await ctx
        .http()
        .post(`/api/orders/${res.body.id}/pay`)
        .set(bearer(buyer.token))
        .expect(200);
      await settled();

      expect(paid.body.status).toBe('PAID');
      expect(push.calls).toHaveLength(1);
    });

    it('forgets tokens FCM reports as unregistered, keeps the rest', async () => {
      const buyer = await register(ctx, 'BUYER');
      const seller = await register(ctx, 'SELLER');
      const live = tokenFor('live');
      const uninstalled = tokenFor('uninstalled');
      await addDevice(buyer.token, live);
      await addDevice(buyer.token, uninstalled);
      const id = await paidOrder(buyer, seller);
      push.dead.add(uninstalled);

      await ctx.http().post(`/api/orders/${id}/ship`).set(bearer(seller.token)).expect(200);
      await settled();

      expect(await tokensOf(buyer.id)).toEqual([live]);
    });
  });
});
