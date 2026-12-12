-- Existing orders have no client key. New requests are scoped to one diner and kitchen.
ALTER TABLE orders ADD COLUMN client_request_id TEXT;
CREATE UNIQUE INDEX idx_order_request ON orders(kitchen_id, diner_id, client_request_id);
