import type { Hono } from 'hono';
import { sendApnsToUsers } from './apns';
import { conflict, requireOrder, requireReservation, requireStock } from './orderTransactions';
import { type AppEnv, type AppVariables, nowIso, todayBeijingDate, addDaysIso, round1, normalizeOpenStatus } from './runtime';
import { deriveStockStatusFromNumbers, normalizeInventoryMode, normalizeStockStatus } from './inventory';

export async function getReservedStockMap(db: D1Database, kitchenId: number): Promise<Map<number, number>> {
  const rows = await db
    .prepare(
      `SELECT ingredient_id, SUM(amount) AS total
       FROM stock_reservations
       WHERE kitchen_id = ? AND status = 'reserved'
       GROUP BY ingredient_id`,
    )
    .bind(kitchenId)
    .all<{ ingredient_id: number; total: number }>();
  const map = new Map<number, number>();
  for (const r of rows.results) {
    map.set(Number(r.ingredient_id), round1(Number(r.total ?? 0)));
  }
  return map;
}

function validateOrderSchedule(params: {
  orderDate: string;
  mealTimeType: string;
  mealTimeStart: string | null;
  mealTimeEnd: string | null;
}): string | null {
  const { orderDate, mealTimeType, mealTimeStart, mealTimeEnd } = params;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(orderDate)) return 'order_date_invalid';
  const today = todayBeijingDate();
  const maxDate = addDaysIso(today, 365);
  if (orderDate < today) return 'order_date_past';
  if (orderDate > maxDate) return 'order_date_invalid';

  if (!['asap', 'point', 'range'].includes(mealTimeType)) return 'meal_time_invalid';
  if (mealTimeType === 'asap') {
    if (orderDate !== today) return 'asap_requires_today';
    return null;
  }
  const hmRe = /^([01]\d|2[0-3]):[0-5]\d$/;
  if (!mealTimeStart || !hmRe.test(mealTimeStart)) return 'meal_time_invalid';
  if (mealTimeType === 'range' && mealTimeEnd) {
    if (!hmRe.test(mealTimeEnd) || mealTimeEnd <= mealTimeStart) return 'meal_time_invalid';
  }
  return null;
}

// ---------- Orders ----------

export async function hydrateOrders(db: D1Database, rawOrders: Record<string, unknown>[]) {
  if (rawOrders.length === 0) return [];
  const orderIds = rawOrders.map((o) => Number(o.id));
  const kitchenIds = Array.from(new Set(rawOrders.map((o) => Number(o.kitchen_id))));

  const itemRows = await db
    .prepare(
      `SELECT * FROM order_items WHERE order_id IN (${orderIds.map(() => '?').join(',')}) ORDER BY id ASC`,
    )
    .bind(...orderIds)
    .all<Record<string, unknown>>();
  const kitchenRows = await db
    .prepare(
      `SELECT id, name FROM kitchens WHERE id IN (${kitchenIds.map(() => '?').join(',')})`,
    )
    .bind(...kitchenIds)
    .all<{ id: number; name: string }>();

  const itemsByOrder = new Map<number, Record<string, unknown>[]>();
  for (const item of itemRows.results) {
    const oid = Number(item.order_id);
    const list = itemsByOrder.get(oid) ?? [];
    list.push(item);
    itemsByOrder.set(oid, list);
  }
  const kitchenName = new Map<number, string>();
  for (const k of kitchenRows.results) kitchenName.set(Number(k.id), k.name);

  return rawOrders.map((o) => ({
    ...o,
    items: itemsByOrder.get(Number(o.id)) ?? [],
    kitchen_name: kitchenName.get(Number(o.kitchen_id)) ?? '',
  }));
}

export async function createOrderInternal(
  env: AppEnv,
  params: {
    uid: string;
    kitchenId: number;
    clientRequestId?: string;
    isManager: boolean;
    items: { dishId: number; dishName?: string; quantity: number }[];
    dinerName: string;
    note: string;
    orderDate: string;
    mealTimeType: string;
    mealTimeStart: string | null;
    mealTimeEnd: string | null;
  },
): Promise<{ ok: true; order: Record<string, unknown> } | { ok: false; error: string; status: 400 | 403 | 404 }> {
  const key = params.clientRequestId ?? crypto.randomUUID();
  if (typeof key !== 'string' || !/^[a-zA-Z0-9_-]{1,100}$/.test(key)) {
    return { ok: false, error: 'invalid_request_id', status: 400 };
  }
  const lookup = () => env.DB.prepare(
    'SELECT * FROM orders WHERE kitchen_id = ? AND diner_id = ? AND client_request_id = ?',
  ).bind(params.kitchenId, params.uid, key).first<Record<string, unknown>>();
  const respond = async (row: Record<string, unknown>) => {
    const [order] = await hydrateOrders(env.DB, [row]);
    return { ok: true as const, order };
  };
  if (params.clientRequestId) {
    const existing = await lookup();
    if (existing) return respond(existing);
  }
  if (!Array.isArray(params.items) || params.items.some(i => !i || !Number.isInteger(i.quantity) || i.quantity < 1)) {
    return { ok: false, error: 'quantity_invalid', status: 400 };
  }
  const cleanItems = params.items.filter((i) => Number.isFinite(Number(i.dishId)) && Number(i.quantity) > 0);
  if (cleanItems.length === 0) return { ok: false, error: 'order_items_required', status: 400 };
  if (cleanItems.length > 50) return { ok: false, error: 'order_too_many_items', status: 400 };

  const schedErr = validateOrderSchedule({
    orderDate: params.orderDate,
    mealTimeType: params.mealTimeType,
    mealTimeStart: params.mealTimeStart,
    mealTimeEnd: params.mealTimeEnd,
  });
  if (schedErr) return { ok: false, error: schedErr, status: 400 };

  const kitchen = await env.DB.prepare('SELECT id, owner_id, name, open_status, inventory_mode FROM kitchens WHERE id = ?')
    .bind(params.kitchenId)
    .first<{ id: number; owner_id: string; name: string; open_status: string; inventory_mode: string }>();
  if (!kitchen) return { ok: false, error: 'kitchen_not_found', status: 404 };
  if (!params.isManager && normalizeOpenStatus(kitchen.open_status) === 'closed') {
    return { ok: false, error: 'kitchen_closed', status: 400 };
  }

  if (!params.isManager && kitchen.open_status === 'reservation' && params.mealTimeType === 'asap') {
    return { ok: false, error: 'reservation_time_required', status: 400 };
  }

  // Server-authoritative dish validation (belonging to kitchen, available, visible to diner)
  const dishIds = Array.from(new Set(cleanItems.map((i) => Number(i.dishId))));
  const dishRows = await env.DB.prepare(
    `SELECT id, kitchen_id, name, prep_status, is_available, is_public FROM dishes
     WHERE id IN (${dishIds.map(() => '?').join(',')})`,
  )
    .bind(...dishIds)
    .all<{ id: number; kitchen_id: number; name: string; prep_status: string; is_available: number; is_public: number }>();
  const dishById = new Map(dishRows.results.map((d) => [Number(d.id), d]));

  const validatedItems: { dishId: number; dishName: string; quantity: number }[] = [];
  for (const item of cleanItems) {
    const qty = Math.floor(Number(item.quantity));
    if (qty <= 0 || qty > 99) return { ok: false, error: 'quantity_invalid', status: 400 };
    const dish = dishById.get(Number(item.dishId));
    if (!dish || Number(dish.kitchen_id) !== params.kitchenId) {
      return { ok: false, error: 'dish_not_in_kitchen', status: 400 };
    }
    if (!params.isManager && Number(dish.is_public) === 0) {
      return { ok: false, error: 'dish_not_in_kitchen', status: 403 };
    }
    if (Number(dish.is_available) === 0 || (kitchen.inventory_mode === 'light' && dish.prep_status === 'unavailable')) {
      return { ok: false, error: `dish_not_orderable:${dish.name}`, status: 400 };
    }
    validatedItems.push({ dishId: dish.id, dishName: dish.name, quantity: qty });
  }

  const now = nowIso();
  const summary = validatedItems.map((i) => `${i.dishName}×${i.quantity}`).join('、');
  const scope = [params.kitchenId, params.uid, key] as const;
  try {
    await env.DB.batch([
      env.DB.prepare(
        `INSERT INTO orders
          (kitchen_id, diner_id, client_request_id, owner_id, diner_name, status, note,
           order_date, meal_time_type, meal_time_start, meal_time_end, created_at)
         VALUES (?, ?, ?, ?, ?, 'pending', ?, ?, ?, ?, ?, ?)`,
      ).bind(...scope, kitchen.owner_id, params.dinerName, params.note, params.orderDate,
        params.mealTimeType, params.mealTimeStart, params.mealTimeEnd, now),
      env.DB.prepare(
        `INSERT INTO order_items (order_id, dish_id, dish_name, quantity)
         SELECT o.id, j.value ->> '$.dishId', j.value ->> '$.dishName', j.value ->> '$.quantity'
         FROM orders o, json_each(?) j
         WHERE o.kitchen_id = ? AND o.diner_id = ? AND o.client_request_id = ?`,
      ).bind(JSON.stringify(validatedItems), ...scope),
      env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
         SELECT m.user_id, o.kitchen_id, o.id, ?, ?, ?
         FROM orders o JOIN kitchen_members m ON m.kitchen_id = o.kitchen_id
         WHERE o.kitchen_id = ? AND o.diner_id = ? AND o.client_request_id = ?
           AND m.role IN ('owner','chef','member') AND m.user_id <> o.diner_id`,
      ).bind(`${params.dinerName} 刚点了菜`, summary, now, ...scope),
    ]);
  } catch (error) {
    // Another request with this key may have committed while we validated the menu.
    const winner = await lookup();
    if (winner) return respond(winner);
    throw error;
  }
  const created = (await lookup())!;
  const mgrRows = await env.DB.prepare(
    `SELECT user_id FROM kitchen_members
     WHERE kitchen_id = ? AND role IN ('owner','chef','member') AND user_id <> ?`,
  )
    .bind(params.kitchenId, params.uid)
    .all<{ user_id: string }>()
    .catch(() => ({ results: [] as { user_id: string }[] }));
  if (mgrRows.results.length > 0) {
    await sendApnsToUsers(
      env,
      mgrRows.results.map((r) => r.user_id),
      {
        title: `${params.dinerName} 刚点了菜`,
        body: summary,
        kitchenId: params.kitchenId,
        orderId: Number(created.id),
      },
    ).catch(() => {});
  }
  return respond(created);
}

interface OrderAccess {
  canViewKitchen(env: AppEnv, kitchenId: number, uid: string): Promise<boolean>;
  getMembership(db: D1Database, kitchenId: number, uid: string): Promise<{canManage: boolean} | null>;
}

// Register after the shared /api authentication middleware. H5 uses the same order service.
export function registerOrderRoutes(
  app: Hono<{ Bindings: AppEnv; Variables: AppVariables }>,
  { canViewKitchen, getMembership }: OrderAccess,
) {
  app.post('/api/orders', async (c) => {
    const uid = c.get('userId');
    const body = await c.req.json<{
      clientRequestId?: string;
      kitchenId?: number;
      items?: { dishId: number; dishName?: string; quantity: number }[];
      dinerName?: string;
      note?: string;
      orderDate?: string;
      mealTimeType?: string;
      mealTimeStart?: string | null;
      mealTimeEnd?: string | null;
    }>();
    const kitchenId = Number(body.kitchenId);
    if (!(await canViewKitchen(c.env, kitchenId, uid))) {
      return c.json({ error: 'forbidden' }, 403);
    }
    const membership = await getMembership(c.env.DB, kitchenId, uid);

    const result = await createOrderInternal(c.env, {
      clientRequestId: body.clientRequestId,
      uid,
      kitchenId,
      isManager: membership?.canManage === true,
      items: body.items ?? [],
      dinerName: (body.dinerName ?? '').trim() || c.get('userName') || '朋友',
      note: (body.note ?? '').trim(),
      orderDate: body.orderDate || todayBeijingDate(),
      mealTimeType: body.mealTimeType || 'asap',
      mealTimeStart: body.mealTimeStart ?? null,
      mealTimeEnd: body.mealTimeEnd ?? null,
    });
    if (!result.ok) return c.json({ error: result.error }, result.status);
    return c.json({ order: result.order }, 201);
  });

  app.get('/api/orders/mine', async (c) => {
    const uid = c.get('userId');
    const rows = await c.env.DB.prepare(
      'SELECT * FROM orders WHERE diner_id = ? ORDER BY created_at DESC LIMIT 60',
    )
      .bind(uid)
      .all<Record<string, unknown>>();
    return c.json({ orders: await hydrateOrders(c.env.DB, rows.results) });
  });

  app.get('/api/orders/received', async (c) => {
    const uid = c.get('userId');
    const rawIds = (c.req.query('kitchenIds') ?? '')
      .split(',')
      .map((s) => Number(s.trim()))
      .filter(Number.isFinite);
    if (rawIds.length === 0) return c.json({ orders: [] });

    // Restrict strictly to kitchens the caller manages (owner / chef)
    const memberRows = await c.env.DB.prepare(
      `SELECT kitchen_id FROM kitchen_members
       WHERE user_id = ? AND role IN ('owner', 'chef', 'member')
         AND kitchen_id IN (${rawIds.map(() => '?').join(',')})`,
    )
      .bind(uid, ...rawIds)
      .all<{ kitchen_id: number }>();
    const allowedIds = memberRows.results.map((r) => Number(r.kitchen_id));
    if (allowedIds.length === 0) return c.json({ orders: [] });

    const rows = await c.env.DB.prepare(
      `SELECT * FROM orders WHERE kitchen_id IN (${allowedIds.map(() => '?').join(',')})
       ORDER BY created_at DESC LIMIT 60`,
    )
      .bind(...allowedIds)
      .all<Record<string, unknown>>();
    return c.json({ orders: await hydrateOrders(c.env.DB, rows.results) });
  });

  app.get('/api/orders/:id', async (c) => {
    const uid = c.get('userId');
    const id = Number(c.req.param('id'));
    const order = await c.env.DB.prepare('SELECT * FROM orders WHERE id = ?')
      .bind(id)
      .first<Record<string, unknown>>();
    if (!order) return c.json({ error: 'order_not_found' }, 404);
    const isDiner = String(order.diner_id) === uid;
    const m = await getMembership(c.env.DB, Number(order.kitchen_id), uid);
    // Guests cannot inspect other diners' orders
    if (!isDiner && !m?.canManage) return c.json({ error: 'forbidden' }, 403);
    const [hydrated] = await hydrateOrders(c.env.DB, [order]);
    return c.json({ order: hydrated });
  });

  app.post('/api/orders/:id/ack', async (c) => {
    const uid = c.get('userId');
    const id = Number(c.req.param('id'));
    const order = await c.env.DB.prepare(
      'SELECT kitchen_id, diner_id, status, acked_at FROM orders WHERE id = ?',
    )
      .bind(id)
      .first<{ kitchen_id: number; diner_id: string; status: string; acked_at: string | null }>();
    if (!order) return c.json({ error: 'order_not_found' }, 404);
    const m = await getMembership(c.env.DB, order.kitchen_id, uid);
    if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
    if (order.status !== 'pending') return c.json({ error: 'order_not_pending' }, 400);

    const now = nowIso();
    const stmts: D1PreparedStatement[] = [
      requireOrder(c.env.DB, id, 'pending'),
      c.env.DB.prepare('INSERT INTO transaction_guards (transition) SELECT 1 FROM orders WHERE id = ? AND acked_at IS NOT ?').bind(id, order.acked_at),
      c.env.DB.prepare('UPDATE orders SET acked_at = COALESCE(acked_at, ?) WHERE id = ?').bind(now, id),
    ];
    if (!order.acked_at && order.diner_id !== uid) {
      stmts.push(
        c.env.DB.prepare(
          `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
           VALUES (?, ?, ?, '大厨已看到你的点单', '正在安排中', ?)`,
        ).bind(order.diner_id, order.kitchen_id, id, now),
      );
    }
    await c.env.DB.batch(stmts);
    if (!order.acked_at && order.diner_id !== uid) {
      await sendApnsToUsers(c.env, [order.diner_id], {
        title: '大厨已看到你的点单',
        body: '正在安排中',
        kitchenId: order.kitchen_id,
        orderId: id,
      }).catch(() => {});
    }
    return c.json({ ok: true });
  });

  // Concurrency-safe order acceptance supporting Phase 4 inventory modes ('light' | 'smart' | 'exact'):
  // - light: accepts directly without stock blocking
  // - smart: accepts directly and auto-adds missing/out ingredients to shopping list
  // - exact + instant (order_date <= today): checks available stock (stock - reserved) and deducts atomically with rollback
  // - exact + future reservation (order_date > today): allows shortage! Reserves available stock in stock_reservations and adds shortfall to shopping_list_items
  app.post('/api/orders/:id/accept', async (c) => {
    const uid = c.get('userId');
    const id = Number(c.req.param('id'));
    const order = await c.env.DB.prepare('SELECT * FROM orders WHERE id = ?')
      .bind(id)
      .first<{
        id: number;
        kitchen_id: number;
        diner_id: string;
        diner_name: string;
        status: string;
        order_date: string;
        acked_at: string | null;
      }>();
    if (!order) return c.json({ error: 'order_not_found' }, 404);
    const m = await getMembership(c.env.DB, order.kitchen_id, uid);
    if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
    if (order.status !== 'pending') return c.json({ error: 'order_not_pending' }, 400);

    for (let attempt = 0; ; attempt++) {
      const guards = [requireOrder(c.env.DB, id, 'pending')];
      const kitchen = await c.env.DB.prepare(
        'SELECT name, link_ingredients, inventory_mode FROM kitchens WHERE id = ?',
      )
        .bind(order.kitchen_id)
        .first<{ name: string; link_ingredients: number; inventory_mode?: string }>();
      const inventoryMode = normalizeInventoryMode(
        kitchen?.inventory_mode,
        (kitchen?.link_ingredients ?? 1) !== 0,
      );
      const today = todayBeijingDate();
      const isFutureReservation = String(order.order_date ?? '') > today;

      const deductedLogEntries: { ingId: number; need: number; after: number; alertThreshold: number }[] = [];
      const reservationEntries: { ingId: number; amount: number }[] = [];
      const autoShoppingEntries: {
        ingId: number;
        name: string;
        amount: number | null;
        unit: string;
        note: string;
      }[] = [];

      if (inventoryMode !== 'light') {
        const items = await c.env.DB.prepare(
          'SELECT dish_id, dish_name, quantity FROM order_items WHERE order_id = ?',
        )
          .bind(id)
          .all<{ dish_id: number | null; dish_name: string; quantity: number }>();
        const recipes = await c.env.DB.prepare(
          'SELECT dish_id, ingredient_id, amount FROM dish_ingredients WHERE kitchen_id = ?',
        )
          .bind(order.kitchen_id)
          .all<{ dish_id: number; ingredient_id: number; amount: number }>();
        const ings = await c.env.DB.prepare('SELECT * FROM ingredients WHERE kitchen_id = ?')
          .bind(order.kitchen_id)
          .all<{
            id: number;
            name: string;
            unit: string;
            stock: number;
            alert_threshold: number;
            stock_status: string;
            expires_at: string | null;
          }>();

        const wanted = new Map<number, number>();
        const dishNameById = new Map<number, string>();
        for (const item of items.results) {
          if (item.dish_id != null) {
            wanted.set(item.dish_id, (wanted.get(item.dish_id) ?? 0) + item.quantity);
            dishNameById.set(item.dish_id, item.dish_name);
          }
        }

        const needed = new Map<number, number>();
        const dishNames = new Map<number, string[]>();
        for (const r of recipes.results) {
          const qty = wanted.get(r.dish_id) ?? 0;
          if (qty > 0 && r.amount > 0) {
            needed.set(r.ingredient_id, (needed.get(r.ingredient_id) ?? 0) + r.amount * qty);
            const list = dishNames.get(r.ingredient_id) ?? [];
            const dn = dishNameById.get(r.dish_id);
            if (dn && !list.includes(dn)) list.push(dn);
            dishNames.set(r.ingredient_id, list);
          }
        }

        const ingById = new Map(ings.results.map((i) => [i.id, i]));
        const sortedNeeded = Array.from(needed.entries()).sort((a, b) => a[0] - b[0]);

        if (inventoryMode === 'smart') {
          // Smart mode: never block acceptance; queue 'out' or expired ingredients into shopping list
          for (const [ingId] of sortedNeeded) {
            const ing = ingById.get(ingId);
            if (!ing) continue;
            const st = normalizeStockStatus(ing.stock_status);
            const isExpired = ing.expires_at != null && ing.expires_at.slice(0, 10) < today;
            if (st === 'out' || isExpired) {
              autoShoppingEntries.push({
                ingId: ing.id,
                name: ing.name,
                amount: null,
                unit: ing.unit || '适量',
                note: `来自${order.diner_name}的点单（${(dishNames.get(ingId) ?? []).join('、')}）`,
              });
            }
          }
        } else if (inventoryMode === 'exact' && isFutureReservation) {
          // Exact mode + future reservation: allow shortage! Reserve available stock & send shortfall to shopping list
          const reservedMap = await getReservedStockMap(c.env.DB, order.kitchen_id);
          for (const [ingId, rawNeed] of sortedNeeded) {
            const ing = ingById.get(ingId);
            if (!ing) continue;
            const need = round1(rawNeed);
            const alreadyReserved = reservedMap.get(ingId) ?? 0;
            guards.push(requireStock(c.env.DB, ing, alreadyReserved));
            const isExpired = ing.expires_at != null && ing.expires_at.slice(0, 10) < order.order_date;
            const available = isExpired ? 0 : Math.max(0, round1(ing.stock - alreadyReserved));
            const toReserve = round1(Math.min(available, need));
            const shortfall = round1(Math.max(0, need - toReserve));
            if (toReserve > 0) {
              reservationEntries.push({ ingId: ing.id, amount: toReserve });
            }
            if (shortfall > 0) {
              autoShoppingEntries.push({
                ingId: ing.id,
                name: ing.name,
                amount: shortfall,
                unit: ing.unit,
                note: `${order.order_date} 预约备菜（${(dishNames.get(ingId) ?? []).join('、')}）`,
              });
            }
          }
        } else if (inventoryMode === 'exact') {
          // Exact mode + instant order (today): enforce stock + reservations and deduct atomically
          const reservedMap = await getReservedStockMap(c.env.DB, order.kitchen_id);
          const problems: {
            ingredient_id: number;
            ingredient_name: string;
            unit: string;
            needed: number;
            stock: number;
            short: number;
            dishes: string;
          }[] = [];

          for (const [ingId, rawNeed] of sortedNeeded) {
            const ing = ingById.get(ingId);
            if (!ing) continue;
            const need = round1(rawNeed);
            const reserved = reservedMap.get(ingId) ?? 0;
            const available = Math.max(0, round1(ing.stock - reserved));
            const isExpired = ing.expires_at != null && ing.expires_at.slice(0, 10) < today;
            if (isExpired || need > available) {
              problems.push({
                ingredient_id: ing.id,
                ingredient_name: isExpired ? `${ing.name}（已过期）` : ing.name,
                unit: ing.unit,
                needed: need,
                stock: available,
                short: round1(Math.max(0, need - available)),
                dishes: (dishNames.get(ingId) ?? []).join('、'),
              });
            }
          }

          if (problems.length > 0) {
            return c.json({ ok: false, problems });
          }

          for (const [ingId, rawNeed] of sortedNeeded) {
            const ing = ingById.get(ingId);
            if (!ing) continue;
            const need = round1(rawNeed);
            guards.push(requireStock(c.env.DB, ing, reservedMap.get(ingId) ?? 0));
            deductedLogEntries.push({
              ingId,
              need,
              after: round1(ing.stock - need),
              alertThreshold: Number(ing.alert_threshold ?? 0),
            });
          }
        }
      }

      // Finalize accepted order + stock logs / reservations / auto shopping items + diner notification
      const now = nowIso();
      const finalStatements: D1PreparedStatement[] = [
        ...guards,
        ...deductedLogEntries.flatMap((d) => [
          c.env.DB.prepare('UPDATE ingredients SET stock = ?, stock_status = ? WHERE id = ?').bind(
            d.after, deriveStockStatusFromNumbers(d.after, d.alertThreshold),
            d.ingId,
          ),
          c.env.DB.prepare(
            `INSERT INTO stock_logs (kitchen_id, actor_id, order_id, ingredient_id, mode, change, balance, reason, created_at)
             VALUES (?, ?, ?, ?, 'order', ?, ?, ?, ?)`,
          ).bind(
            order.kitchen_id,
            uid,
            id,
            d.ingId,
            -d.need,
            d.after,
            `做菜用掉（${order.diner_name}点的）`,
            now,
          ),
        ]),
        ...reservationEntries.map((r) =>
          c.env.DB.prepare(
            `INSERT INTO stock_reservations (kitchen_id, order_id, ingredient_id, amount, status, created_at, updated_at)
             VALUES (?, ?, ?, ?, 'reserved', ?, ?)
             ON CONFLICT(order_id, ingredient_id) DO UPDATE SET amount = excluded.amount, status = 'reserved', updated_at = excluded.updated_at`,
          ).bind(order.kitchen_id, id, r.ingId, r.amount, now, now),
        ),
        ...autoShoppingEntries.map((s) =>
          c.env.DB.prepare(
            `INSERT INTO shopping_list_items
               (kitchen_id, ingredient_id, name, amount, unit, source_type, source_order_ids, note, checked, created_by, created_at, updated_at)
             VALUES (?, ?, ?, ?, ?, 'order', ?, ?, 0, ?, ?, ?)`,
          ).bind(
            order.kitchen_id,
            s.ingId,
            s.name,
            s.amount,
            s.unit,
            JSON.stringify([id]),
            s.note,
            uid,
            now,
            now,
          ),
        ),
        c.env.DB.prepare(
          `UPDATE orders SET status = 'accepted', acked_at = COALESCE(acked_at, ?), decided_at = ?
           WHERE id = ? AND status = 'pending'`,
        ).bind(now, now, id),
      ];
      if (order.diner_id !== uid) {
        finalStatements.push(
          c.env.DB.prepare(
            `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
             VALUES (?, ?, ?, ?, ?, ?)`,
          ).bind(
            order.diner_id,
            order.kitchen_id,
            id,
            isFutureReservation
              ? `${kitchen?.name ?? '厨房'}已确认你的预约`
              : `${kitchen?.name ?? '厨房'}开始做了`,
            isFutureReservation ? `主厨已接下 ${order.order_date} 的预约，会提前备菜` : '主厨已接单，正在准备中',
            now,
          ),
        );
      }
      try {
        await c.env.DB.batch(finalStatements);
      } catch (err) {
        const reason = conflict(err);
        if (reason === 'stock_conflict' && attempt < 3) continue;
        if (reason) return c.json({ error: reason }, 409);
        throw err;
      }
      if (order.diner_id !== uid) {
        await sendApnsToUsers(c.env, [order.diner_id], {
          title: isFutureReservation
            ? `${kitchen?.name ?? '厨房'}已确认你的预约`
            : `${kitchen?.name ?? '厨房'}开始做了`,
          body: isFutureReservation
            ? `主厨已接下 ${order.order_date} 的预约，会提前备菜`
            : '主厨已接单，正在准备中',
          kitchenId: order.kitchen_id,
          orderId: id,
        }).catch(() => {});
      }
      return c.json({
        ok: true,
        problems: [],
        is_reservation: isFutureReservation,
        reserved_count: reservationEntries.length,
        shopping_added: autoShoppingEntries.length,
      });
    }
  });

  app.post('/api/orders/:id/finish', async (c) => {
    const uid = c.get('userId');
    const id = Number(c.req.param('id'));
    const order = await c.env.DB.prepare('SELECT kitchen_id, diner_id, diner_name, status FROM orders WHERE id = ?')
      .bind(id)
      .first<{ kitchen_id: number; diner_id: string; diner_name: string; status: string }>();
    if (!order) return c.json({ error: 'order_not_found' }, 404);
    const m = await getMembership(c.env.DB, order.kitchen_id, uid);
    if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
    if (order.status === 'done') return c.json({ ok: true });
    if (order.status !== 'accepted') return c.json({ error: 'order_not_accepted' }, 400);

    const now = nowIso();
    // Idempotently consume any active stock reservations tied to this order upon completion
    const activeRes = await c.env.DB.prepare(
      `SELECT sr.id, sr.ingredient_id, sr.amount, i.stock, i.alert_threshold
       FROM stock_reservations sr
       JOIN ingredients i ON i.id = sr.ingredient_id
       WHERE sr.order_id = ? AND sr.status = 'reserved'`,
    )
      .bind(id)
      .all<{ id: number; ingredient_id: number; amount: number; stock: number; alert_threshold: number }>();

    const stmts: D1PreparedStatement[] = [
      requireOrder(c.env.DB, id, 'accepted'),
      c.env.DB.prepare(`UPDATE meal_events SET status = 'completed', completed_at = ? WHERE linked_order_id = ? AND status = 'confirmed'`).bind(now, id),
      c.env.DB.prepare(`UPDATE orders SET status = 'done', done_at = ? WHERE id = ? AND status = 'accepted'`).bind(
        now,
        id,
      ),
    ];

    for (const r of activeRes.results) {
      stmts.push(requireReservation(c.env.DB, r));
      const deduct = round1(Math.min(Number(r.stock), Number(r.amount)));
      const nextStock = Math.max(0, round1(Number(r.stock) - deduct));
      const nextStatus = deriveStockStatusFromNumbers(nextStock, Number(r.alert_threshold ?? 0));
      stmts.push(
        c.env.DB.prepare(
          `UPDATE stock_reservations SET status = 'consumed', updated_at = ? WHERE id = ? AND status = 'reserved'`,
        ).bind(now, r.id),
      );
      if (deduct > 0) {
        stmts.push(
          c.env.DB.prepare('UPDATE ingredients SET stock = ?, stock_status = ? WHERE id = ?').bind(
            nextStock,
            nextStatus,
            r.ingredient_id,
          ),
          c.env.DB.prepare(
            `INSERT INTO stock_logs (kitchen_id, actor_id, order_id, ingredient_id, mode, change, balance, reason, created_at)
             VALUES (?, ?, ?, ?, 'order', ?, ?, ?, ?)`,
          ).bind(
            order.kitchen_id,
            uid,
            id,
            r.ingredient_id,
            -deduct,
            nextStock,
            `预约出餐核销（${order.diner_name}）`,
            now,
          ),
        );
      }
    }

    if (order.diner_id !== uid) {
      stmts.push(
        c.env.DB.prepare(
          `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
           VALUES (?, ?, ?, '已出餐，快来开饭！', '大厨已经做好了', ?)`,
        ).bind(order.diner_id, order.kitchen_id, id, now),
      );
    }
    await c.env.DB.batch(stmts);
    if (order.diner_id !== uid) {
      await sendApnsToUsers(c.env, [order.diner_id], {
        title: '已出餐，快来开饭！',
        body: '大厨已经做好了',
        kitchenId: order.kitchen_id,
        orderId: id,
      }).catch(() => {});
    }
    return c.json({ ok: true, consumed_reservations: activeRes.results.length });
  });

  // Phase 4: Manager cancels an accepted (e.g. future reservation) order before finishing and releases stock reservations
  app.post('/api/orders/:id/release', async (c) => {
    const uid = c.get('userId');
    const id = Number(c.req.param('id'));
    const order = await c.env.DB.prepare('SELECT kitchen_id, diner_id, status FROM orders WHERE id = ?')
      .bind(id)
      .first<{ kitchen_id: number; diner_id: string; status: string }>();
    if (!order) return c.json({ error: 'order_not_found' }, 404);
    const m = await getMembership(c.env.DB, order.kitchen_id, uid);
    if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
    if (order.status !== 'accepted') return c.json({ error: 'order_not_accepted' }, 400);

    const body = await c.req.json<{ reason?: string }>().catch(() => ({ reason: '' }));
    const reason = (body.reason ?? '').trim();
    const now = nowIso();

    const resCountRow = await c.env.DB.prepare(
      `SELECT COUNT(*) AS cnt FROM stock_reservations WHERE order_id = ? AND status = 'reserved'`,
    )
      .bind(id)
      .first<{ cnt: number }>();

    const stmts: D1PreparedStatement[] = [
      requireOrder(c.env.DB, id, 'accepted'),
      c.env.DB.prepare(`UPDATE meal_events SET status = 'cancelled', cancelled_at = ? WHERE linked_order_id = ? AND status = 'confirmed'`).bind(now, id),
      c.env.DB.prepare(
        `UPDATE orders SET status = 'cancelled', reject_reason = ?, cancelled_at = ? WHERE id = ? AND status = 'accepted'`,
      ).bind(reason, now, id),
      c.env.DB.prepare(
        `UPDATE stock_reservations SET status = 'released', updated_at = ? WHERE order_id = ? AND status = 'reserved'`,
      ).bind(now, id),
      c.env.DB.prepare(
        `DELETE FROM shopping_list_items
         WHERE kitchen_id = ? AND source_type = 'order' AND checked = 0 AND source_order_ids = ?`,
      ).bind(order.kitchen_id, JSON.stringify([id])),
    ];
    if (order.diner_id !== uid) {
      stmts.push(
        c.env.DB.prepare(
          `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
           VALUES (?, ?, ?, '预约已取消', ?, ?)`,
        ).bind(order.diner_id, order.kitchen_id, id, reason || '主厨已取消本次预约安排', now),
      );
    }
    await c.env.DB.batch(stmts);
    return c.json({ ok: true, released_reservations: Number(resCountRow?.cnt ?? 0) });
  });

  app.post('/api/orders/:id/reject', async (c) => {
    const uid = c.get('userId');
    const id = Number(c.req.param('id'));
    const order = await c.env.DB.prepare('SELECT kitchen_id, diner_id, status FROM orders WHERE id = ?')
      .bind(id)
      .first<{ kitchen_id: number; diner_id: string; status: string }>();
    if (!order) return c.json({ error: 'order_not_found' }, 404);
    const m = await getMembership(c.env.DB, order.kitchen_id, uid);
    if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
    if (order.status !== 'pending') return c.json({ error: 'order_not_pending' }, 400);

    const body = await c.req.json<{ reason?: string }>();
    const reason = (body.reason ?? '').trim();
    const now = nowIso();
    const stmts: D1PreparedStatement[] = [
      requireOrder(c.env.DB, id, 'pending'),
      c.env.DB.prepare(
        `UPDATE orders SET status = 'rejected', reject_reason = ?, decided_at = ? WHERE id = ? AND status = 'pending'`,
      ).bind(reason, now, id),
    ];
    if (order.diner_id !== uid) {
      stmts.push(
        c.env.DB.prepare(
          `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
           VALUES (?, ?, ?, '大厨回复暂时做不了', ?, ?)`,
        ).bind(order.diner_id, order.kitchen_id, id, reason || '可以换一道菜试试看', now),
      );
    }
    await c.env.DB.batch(stmts);
    if (order.diner_id !== uid) {
      await sendApnsToUsers(c.env, [order.diner_id], {
        title: '大厨回复暂时做不了',
        body: reason || '可以换一道菜试试看',
        kitchenId: order.kitchen_id,
        orderId: id,
      }).catch(() => {});
    }
    return c.json({ ok: true });
  });

  app.post('/api/orders/:id/cancel', async (c) => {
    const uid = c.get('userId');
    const id = Number(c.req.param('id'));
    const order = await c.env.DB.prepare('SELECT diner_id, status FROM orders WHERE id = ?')
      .bind(id)
      .first<{ diner_id: string; status: string }>();
    if (!order) return c.json({ error: 'order_not_found' }, 404);
    if (order.diner_id !== uid) return c.json({ error: 'forbidden' }, 403);
    if (order.status === 'accepted') return c.json({ error: 'order_already_accepted' }, 400);
    if (order.status !== 'pending') return c.json({ error: 'order_not_cancelable' }, 400);

    const res = await c.env.DB.prepare(
      `UPDATE orders SET status = 'cancelled', cancelled_at = ? WHERE id = ? AND status = 'pending'`,
    )
      .bind(nowIso(), id)
      .run();
    if ((res.meta.changes ?? 0) === 0) return c.json({ error: 'order_not_cancelable' }, 400);
    return c.json({ ok: true });
  });
}
