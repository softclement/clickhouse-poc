-- Fix Q3: a projection keeps a second sort order (costs extra disk)
ALTER TABLE trips ADD PROJECTION IF NOT EXISTS p_by_dropoff
(SELECT DOLocationID, tip_amount ORDER BY DOLocationID);
ALTER TABLE trips MATERIALIZE PROJECTION p_by_dropoff SETTINGS mutations_sync = 1;

EXPLAIN indexes = 1, projections = 1
SELECT count(), avg(tip_amount) FROM trips WHERE DOLocationID = 132
SETTINGS use_query_condition_cache = 0;

SELECT count(), round(avg(tip_amount), 2) FROM trips WHERE DOLocationID = 132
SETTINGS use_query_condition_cache = 0, log_comment = 'q6_with_projection';

SYSTEM FLUSH LOGS;
SELECT log_comment AS test, query_duration_ms AS ms, read_rows
FROM system.query_log
WHERE type = 'QueryFinish' AND log_comment IN ('q3_nonkey_filter', 'q6_with_projection')
ORDER BY event_time DESC LIMIT 1 BY log_comment;
