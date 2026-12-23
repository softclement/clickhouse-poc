DROP VIEW IF EXISTS trips_hourly_mv;
DROP TABLE IF EXISTS trips_hourly;

CREATE TABLE trips_hourly
(
    hour         DateTime,
    PULocationID UInt16,
    trips        SimpleAggregateFunction(sum, UInt64),
    revenue      SimpleAggregateFunction(sum, Decimal(38,2)),
    dropoffs     AggregateFunction(uniq, UInt16)
)
ENGINE = AggregatingMergeTree
PARTITION BY toYYYYMM(hour)
ORDER BY (PULocationID, hour);

-- Fires on every new INSERT block into trips
CREATE MATERIALIZED VIEW trips_hourly_mv TO trips_hourly AS
SELECT toStartOfHour(pickup_datetime) AS hour, PULocationID,
       count() AS trips, sum(total_amount) AS revenue,
       uniqState(DOLocationID) AS dropoffs
FROM trips GROUP BY hour, PULocationID;

-- One-time backfill of rows loaded before the view existed
INSERT INTO trips_hourly
SELECT toStartOfHour(pickup_datetime) AS hour, PULocationID,
       count(), sum(total_amount), uniqState(DOLocationID)
FROM trips GROUP BY hour, PULocationID;

SELECT sum(trips) AS before_insert FROM trips_hourly;

INSERT INTO trips VALUES
('2024-06-30 23:10:00','2024-06-30 23:30:00',132,230,1,1,17.5,70,10,95),
('2024-06-30 23:15:00','2024-06-30 23:40:00',132,161,2,1,16.0,70,12,97);

SELECT sum(trips) AS after_insert FROM trips_hourly;

SELECT hour, sum(trips) AS total_trips, sum(revenue) AS total_revenue, uniqMerge(dropoffs) AS dropoff_zones
FROM trips_hourly
WHERE PULocationID = 132 AND hour >= '2024-06-30 20:00:00'
GROUP BY hour ORDER BY hour;
