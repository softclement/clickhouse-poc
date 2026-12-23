DROP TABLE IF EXISTS orders;
CREATE TABLE orders (order_id UInt64, status String, amount Decimal(10,2))
ENGINE = MergeTree ORDER BY order_id;

INSERT INTO orders SELECT number, 'NEW', number % 500 FROM numbers(1000000);
SELECT * FROM orders WHERE order_id IN (1, 2) ORDER BY order_id;

-- Mutations rewrite data parts in the background; mutations_sync=1 waits
ALTER TABLE orders UPDATE status = 'PAID' WHERE order_id = 1 SETTINGS mutations_sync = 1;
ALTER TABLE orders DELETE WHERE order_id = 2 SETTINGS mutations_sync = 1;

SELECT * FROM orders WHERE order_id IN (1, 2) ORDER BY order_id;

SELECT command, parts_to_do, is_done
FROM system.mutations WHERE table = 'orders' AND database = currentDatabase()
ORDER BY create_time;

-- Lightweight delete: hides rows now, removes them at a later merge
DELETE FROM orders WHERE order_id = 3;
SELECT count() FROM orders;
