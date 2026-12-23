-- Condition cache off so repeat runs stay comparable
SET use_query_condition_cache = 0;

-- Q1: full-scan GROUP BY
SELECT toStartOfMonth(pickup_datetime) AS month, payment_type,
       count() AS trips, round(avg(total_amount), 2) AS avg_total,
       uniq(DOLocationID) AS zones
FROM trips GROUP BY month, payment_type ORDER BY month, payment_type
SETTINGS log_comment = 'q1_full_scan';

-- Q2: filter on the FIRST sorting-key column -> granules skipped
SELECT count(), uniq(DOLocationID), round(avg(tip_amount), 2)
FROM trips WHERE PULocationID = 132
SETTINGS log_comment = 'q2_key_filter';

-- Q3: filter on a NON-key column -> everything scanned
SELECT count(), uniq(PULocationID), round(avg(tip_amount), 2)
FROM trips WHERE DOLocationID = 132
SETTINGS log_comment = 'q3_nonkey_filter';

-- Q4 vs Q5: exact vs approximate distinct
SELECT uniqExact(pickup_datetime, dropoff_datetime) FROM trips SETTINGS log_comment = 'q4_uniqExact';
SELECT uniq(pickup_datetime, dropoff_datetime) FROM trips SETTINGS log_comment = 'q5_uniq';
