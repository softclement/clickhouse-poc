DROP VIEW IF EXISTS trips_hourly_mv;   -- recreated in 06
TRUNCATE TABLE trips;
-- NYC Yellow Taxi, Jan-Jun 2024, streamed straight from Parquet
INSERT INTO trips
SELECT
    tpep_pickup_datetime, tpep_dropoff_datetime,
    ifNull(PULocationID, 0), ifNull(DOLocationID, 0),
    ifNull(passenger_count, 0), ifNull(payment_type, 0),
    ifNull(trip_distance, 0), ifNull(fare_amount, 0),
    ifNull(tip_amount, 0), ifNull(total_amount, 0)
FROM url('https://d37ci6vzurychx.cloudfront.net/trip-data/yellow_tripdata_2024-{01..06}.parquet', 'Parquet')
WHERE tpep_pickup_datetime >= '2024-01-01' AND tpep_pickup_datetime < '2024-07-01'
  AND fare_amount BETWEEN 0 AND 10000
  AND ifNull(passenger_count, 0) BETWEEN 0 AND 20
SETTINGS log_comment = 'etl_load';

SELECT count() FROM trips;
