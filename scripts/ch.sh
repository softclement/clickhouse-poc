#!/usr/bin/env bash
# Usage: ./scripts/ch.sh            -> interactive CLI
#        ./scripts/ch.sh file.sql   -> run a SQL file
C=(clickhouse-client --user lab --password lab123)
if [ -n "$1" ]; then
  podman exec -i ch "${C[@]}" --echo --time --output-format PrettyCompact < "$1"
else
  podman exec -it ch "${C[@]}"
fi
