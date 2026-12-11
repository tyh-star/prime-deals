import { CartItem } from '../cart/cart-item.entity';
import { DeviceToken } from '../notifications/device-token.entity';
import { Order, OrderItem, OrderStatusLog } from '../orders/order.entity';
import { Product } from '../products/product.entity';
import { User } from '../users/user.entity';
import { DeviceTokens1796947200000 } from './migrations/1796947200000-DeviceTokens';
import { InitialSchema1729400000000 } from './migrations/1729400000000-InitialSchema';

export const ENTITIES = [User, Product, CartItem, Order, OrderItem, OrderStatusLog, DeviceToken];
export const MIGRATIONS = [InitialSchema1729400000000, DeviceTokens1796947200000];
