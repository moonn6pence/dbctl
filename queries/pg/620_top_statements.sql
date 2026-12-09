-- title: 성능 · 느린 쿼리 Top N (pg_stat_statements)
-- param: order_by 정렬 기준 (mean_exec_time | total_exec_time | calls | max_exec_time)
-- param: limit    표시 개수
-- pg_stat_statements 확장 필요 (RDS 는 기본 로드됨, DB 마다 CREATE EXTENSION pg_stat_statements). PG13 이상
SELECT r.rolname                                      AS username,
       d.datname,
       s.calls,
       round(s.mean_exec_time::numeric, 1)            AS mean_ms,
       round(s.max_exec_time::numeric, 1)             AS max_ms,
       round(s.stddev_exec_time::numeric, 1)          AS stddev_ms,
       date_trunc('second', s.total_exec_time * interval '1 millisecond') AS total_time,
       round((100.0 * s.total_exec_time / sum(s.total_exec_time) OVER ())::numeric, 1) AS pct_of_total,
       s.rows,
       round(100.0 * s.shared_blks_hit / nullif(s.shared_blks_hit + s.shared_blks_read, 0), 1) AS cache_hit_pct,
       s.queryid,
       left(regexp_replace(s.query, '\s+', ' ', 'g'), 200) AS query
FROM pg_stat_statements s
JOIN pg_roles r    ON r.oid = s.userid
JOIN pg_database d ON d.oid = s.dbid
ORDER BY s.{{order_by=mean_exec_time}} DESC
LIMIT {{limit:num=50}};
