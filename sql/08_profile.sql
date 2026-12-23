SYSTEM FLUSH LOGS;

SELECT log_comment AS test, query_duration_ms AS ms,
       formatReadableQuantity(read_rows) AS rows_read,
       formatReadableSize(read_bytes) AS bytes_read,
       formatReadableSize(memory_usage) AS peak_memory,
       ProfileEvents['SelectedMarks'] AS granules
FROM system.query_log
WHERE type = 'QueryFinish' AND log_comment LIKE 'q%'
  AND event_time > now() - INTERVAL 10 MINUTE
ORDER BY log_comment, event_time;

EXPLAIN indexes = 1
SELECT count(), avg(tip_amount) FROM trips WHERE PULocationID = 132
SETTINGS use_query_condition_cache = 0;

EXPLAIN indexes = 1
SELECT count(), avg(tip_amount) FROM trips WHERE DOLocationID = 132
SETTINGS use_query_condition_cache = 0;
