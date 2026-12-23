-- Fact table: sorting key = most common filter first, then time
CREATE TABLE IF NOT EXISTS trips
(
    pickup_datetime  DateTime CODEC(Delta, ZSTD(1)),
    dropoff_datetime DateTime CODEC(Delta, ZSTD(1)),
    PULocationID     UInt16,
    DOLocationID     UInt16,
    passenger_count  UInt8,
    payment_type     UInt8,
    trip_distance    Float32,
    fare_amount      Decimal(10,2),
    tip_amount       Decimal(10,2),
    total_amount     Decimal(10,2)
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(pickup_datetime)
ORDER BY (PULocationID, pickup_datetime)
SETTINGS min_bytes_for_wide_part = 0;   -- lab: always report per-column sizes

-- Upsert table: highest version per ORDER BY key wins
CREATE TABLE IF NOT EXISTS orders_rmt
(
    order_id   UInt64,
    status     LowCardinality(String),
    amount     Decimal(10,2),
    version    UInt64,
    is_deleted UInt8 DEFAULT 0
)
ENGINE = ReplacingMergeTree(version, is_deleted)
ORDER BY order_id;

SHOW TABLES;
