SYSTEM FLUSH LOGS;

-- Ingestion speed
SELECT written_rows, round(query_duration_ms/1000, 1) AS seconds,
       formatReadableQuantity(written_rows / (query_duration_ms/1000)) AS rows_per_sec,
       formatReadableSize(memory_usage) AS peak_memory
FROM system.query_log
WHERE log_comment = 'etl_load' AND type = 'QueryFinish' AND query_kind = 'Insert'
ORDER BY event_time DESC LIMIT 1;

-- Table compression
SELECT sum(rows) AS total_rows, count() AS parts,
       formatReadableSize(sum(data_uncompressed_bytes)) AS raw,
       formatReadableSize(sum(data_compressed_bytes)) AS on_disk,
       round(sum(data_uncompressed_bytes) / sum(data_compressed_bytes), 1) AS ratio
FROM system.parts
WHERE database = currentDatabase() AND table = 'trips' AND active;

-- Per-column compression
SELECT name, type,
       formatReadableSize(data_compressed_bytes) AS on_disk,
       round(data_uncompressed_bytes / data_compressed_bytes, 1) AS ratio
FROM system.columns
WHERE database = currentDatabase() AND table = 'trips'
ORDER BY data_compressed_bytes DESC;
