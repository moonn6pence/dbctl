-- title: 크기 · 테이블 bloat 추정
-- param: min_pct 최소 bloat 비율(%)
-- param: min_mb  최소 낭비 크기(MB)
-- 출처: pgexperts/pgx_scripts table_bloat_check.sql (통계 기반 추정치, can_estimate = false 면 추정 불가)
WITH constants AS (
    SELECT current_setting('block_size')::numeric AS bs, 23 AS hdr, 8 AS ma
),
no_stats AS (
    SELECT table_schema, table_name, n_live_tup::numeric AS est_rows, pg_table_size(relid)::numeric AS table_size
    FROM information_schema.columns
    JOIN pg_stat_all_tables AS psut ON table_schema = psut.schemaname AND table_name = psut.relname
    LEFT OUTER JOIN pg_stats ON table_schema = pg_stats.schemaname AND table_name = pg_stats.tablename AND column_name = attname
    WHERE attname IS NULL
      AND table_schema NOT IN ('pg_catalog', 'information_schema')
    GROUP BY table_schema, table_name, relid, n_live_tup
),
null_headers AS (
    SELECT hdr + 1 + (sum(CASE WHEN null_frac <> 0 THEN 1 ELSE 0 END) / 8) AS nullhdr,
           sum((1 - null_frac) * avg_width) AS datawidth,
           max(null_frac) AS maxfracsum,
           schemaname, tablename, hdr, ma, bs
    FROM pg_stats CROSS JOIN constants
    LEFT OUTER JOIN no_stats ON schemaname = no_stats.table_schema AND tablename = no_stats.table_name
    WHERE schemaname NOT IN ('pg_catalog', 'information_schema')
      AND no_stats.table_name IS NULL
      AND EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE schemaname = columns.table_schema AND tablename = columns.table_name)
    GROUP BY schemaname, tablename, hdr, ma, bs
),
data_headers AS (
    SELECT ma, bs, hdr, schemaname, tablename,
           (datawidth + (hdr + ma - (CASE WHEN hdr % ma = 0 THEN ma ELSE hdr % ma END)))::numeric AS datahdr,
           (maxfracsum * (nullhdr + ma - (CASE WHEN nullhdr % ma = 0 THEN ma ELSE nullhdr % ma END))) AS nullhdr2
    FROM null_headers
),
table_estimates AS (
    SELECT schemaname, tablename, bs, reltuples::numeric AS est_rows, relpages * bs AS table_bytes,
           ceil((reltuples * (datahdr + nullhdr2 + 4 + ma - (CASE WHEN datahdr % ma = 0 THEN ma ELSE datahdr % ma END))
                 / (bs - 20))) * bs AS expected_bytes,
           reltoastrelid
    FROM data_headers
    JOIN pg_class ON tablename = relname
    JOIN pg_namespace ON relnamespace = pg_namespace.oid AND schemaname = nspname
    WHERE pg_class.relkind = 'r'
),
estimates_with_toast AS (
    SELECT schemaname, tablename, TRUE AS can_estimate, est_rows,
           table_bytes + (coalesce(toast.relpages, 0) * bs) AS table_bytes,
           expected_bytes + (ceil(coalesce(toast.reltuples, 0) / 4) * bs) AS expected_bytes
    FROM table_estimates
    LEFT OUTER JOIN pg_class AS toast ON table_estimates.reltoastrelid = toast.oid AND toast.relkind = 't'
),
table_estimates_plus AS (
    SELECT schemaname, tablename, can_estimate, est_rows,
           CASE WHEN table_bytes > 0 THEN table_bytes::numeric END AS table_bytes,
           CASE WHEN expected_bytes > 0 THEN expected_bytes::numeric END AS expected_bytes,
           CASE WHEN expected_bytes > 0 AND table_bytes > 0 AND expected_bytes <= table_bytes
                THEN (table_bytes - expected_bytes)::numeric ELSE 0::numeric END AS bloat_bytes
    FROM estimates_with_toast
    UNION ALL
    SELECT table_schema, table_name, FALSE, est_rows, table_size, NULL::numeric, NULL::numeric
    FROM no_stats
),
bloat_data AS (
    SELECT schemaname, tablename, can_estimate, est_rows,
           round(table_bytes / (1024 ^ 2)::numeric, 3) AS table_mb,
           round(expected_bytes / (1024 ^ 2)::numeric, 3) AS expected_mb,
           round(bloat_bytes * 100 / table_bytes) AS pct_bloat,
           round(bloat_bytes / (1024::numeric ^ 2), 2) AS mb_bloat
    FROM table_estimates_plus
)
SELECT current_database() AS database_name, schemaname, tablename, can_estimate, est_rows,
       pct_bloat, mb_bloat, table_mb
FROM bloat_data
WHERE pct_bloat >= {{min_pct:num=50}}
  AND mb_bloat >= {{min_mb:num=20}}
ORDER BY pct_bloat DESC;
