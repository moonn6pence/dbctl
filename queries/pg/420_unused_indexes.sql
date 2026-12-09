-- title: 인덱스 · 안 쓰이는 인덱스 (스캔 적은 순)
-- param: limit 표시 개수
-- 주의: idx_scan 은 stats_since 이후 누적값이고, 복제본(Read Replica)에서만 쓰는 인덱스도 0 으로 보임
--       PK/UNIQUE 인덱스는 스캔이 0 이어도 제약 조건 때문에 지우면 안 됨
SELECT s.schemaname,
       s.relname                                      AS table_name,
       s.indexrelname                                 AS index_name,
       pg_size_pretty(pg_relation_size(s.indexrelid)) AS index_size,
       s.idx_scan, s.idx_tup_read, s.idx_tup_fetch,
       x.indisprimary                                 AS is_pk,
       x.indisunique                                  AS is_unique,
       (SELECT stats_reset FROM pg_stat_database WHERE datname = current_database()) AS stats_since
FROM pg_stat_user_indexes s
JOIN pg_index x ON x.indexrelid = s.indexrelid
ORDER BY s.idx_scan, pg_relation_size(s.indexrelid) DESC
LIMIT {{limit:num=50}};
