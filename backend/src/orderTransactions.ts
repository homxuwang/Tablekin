// D1 batches are atomic, but a zero-row conditional UPDATE alone does not abort a batch.
export function requireOrder(db: D1Database, id: number, status: string) {
  return db.prepare(`INSERT INTO transaction_guards (transition)
    SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM orders WHERE id = ? AND status = ?)`).bind(id, status);
}

export function requireStock(db: D1Database, ingredient: { id: number; stock: number; expires_at: string | null }, reserved: number) {
  return db.prepare(`INSERT INTO transaction_guards (inventory)
    SELECT 1 WHERE NOT EXISTS (
      SELECT 1 FROM ingredients i
      WHERE i.id = ? AND i.stock = ? AND i.expires_at IS ?
        AND ROUND(COALESCE((SELECT SUM(amount) FROM stock_reservations
          WHERE ingredient_id = i.id AND status = 'reserved'), 0), 1) = ?
    )`).bind(ingredient.id, ingredient.stock, ingredient.expires_at, reserved);
}

export function conflict(error: unknown) {
  const message = String(error);
  if (message.includes('order_transition_conflict')) return 'order_state_changed';
  if (message.includes('inventory_snapshot_conflict')) return 'stock_conflict';
  return null;
}

export function requireReservation(db: D1Database, row: {id: number; stock: number; amount: number}) {
  return db.prepare(`INSERT INTO transaction_guards (inventory)
    SELECT 1 WHERE NOT EXISTS (
      SELECT 1 FROM stock_reservations r JOIN ingredients i ON i.id = r.ingredient_id
      WHERE r.id = ? AND r.status = 'reserved' AND r.amount = ? AND i.stock = ?
    )`).bind(row.id, row.amount, row.stock);
}

export function requireMeal(db: D1Database, id: number, status: string) {
  return db.prepare(`INSERT INTO transaction_guards (transition)
    SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM meal_events WHERE id = ? AND status = ?)`).bind(id, status);
}
