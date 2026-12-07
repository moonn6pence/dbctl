-- title: 큰 테이블 TOP 20 (현재 접속한 DB 기준)
SELECT schemaname, relname AS table_name, n_live_tup AS est_rows, n_dead_tup AS dead_rows,
       pg_size_pretty(pg_relation_size(relid)) AS table_size,
       pg_size_pretty(pg_total_relation_size(relid) - pg_relation_size(relid)) AS index_toast_size,
       pg_size_pretty(pg_total_relation_size(relid)) AS total_size,
       last_autovacuum
FROM pg_stat_user_tables
ORDER BY pg_total_relation_size(relid) DESC
LIMIT 20;
