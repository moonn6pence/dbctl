-- title: 인덱스 · 생성/REINDEX 진행 상황
-- phase 설명: https://www.postgresql.org/docs/current/progress-reporting.html#CREATE-INDEX-PROGRESS-REPORTING
SELECT p.pid,
       p.relid::regclass                         AS table_name,
       p.index_relid::regclass                   AS index_name,
       p.command,
       p.phase,
       round(100.0 * p.blocks_done / nullif(p.blocks_total, 0), 1) AS blocks_pct,
       round(100.0 * p.tuples_done / nullif(p.tuples_total, 0), 1) AS tuples_pct,
       date_trunc('second', now() - a.query_start) AS elapsed
FROM pg_stat_progress_create_index p
JOIN pg_stat_activity a ON a.pid = p.pid;
