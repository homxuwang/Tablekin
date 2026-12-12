-- Guard statements insert only on conflicts. A named CHECK aborts the entire D1 batch.
CREATE TABLE transaction_guards (
  transition INTEGER CONSTRAINT order_transition_conflict CHECK (transition IS NULL),
  inventory INTEGER CONSTRAINT inventory_snapshot_conflict CHECK (inventory IS NULL)
);
