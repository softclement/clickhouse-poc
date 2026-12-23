TRUNCATE TABLE orders_rmt;
INSERT INTO orders_rmt (order_id, status, amount, version) VALUES (1,'NEW',100,1), (2,'NEW',200,1);
-- "Update" = insert a newer version
INSERT INTO orders_rmt (order_id, status, amount, version) VALUES (1,'PAID',100,2);
-- "Delete" = insert a newer version flagged is_deleted
INSERT INTO orders_rmt (order_id, status, amount, version, is_deleted) VALUES (2,'NEW',200,2,1);

-- Raw view: old versions can still be there until a merge
SELECT * FROM orders_rmt ORDER BY order_id, version;
-- Correct view: deduplicated at read time
SELECT * FROM orders_rmt FINAL ORDER BY order_id;

-- Force a merge (lab only; expensive on big tables)
-- The flagged row for order 2 stays on disk, so keep using FINAL
OPTIMIZE TABLE orders_rmt FINAL;
SELECT * FROM orders_rmt ORDER BY order_id;
SELECT * FROM orders_rmt FINAL ORDER BY order_id;
