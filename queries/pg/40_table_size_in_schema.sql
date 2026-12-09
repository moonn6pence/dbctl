-- title: 스키마별 큰 테이블 (현재 DB)
-- param: schemas 스키마 이름
-- param: limit   표시 개수
SELECT schemaname, relname AS table_name, n_live_tup AS est_rows,
       pg_size_pretty(pg_relation_size(relid))       AS table_size,
       pg_size_pretty(pg_total_relation_size(relid)) AS total_size
FROM pg_stat_user_tables
WHERE schemaname IN ({{schemas:list=public}})
ORDER BY pg_total_relation_size(relid) DESC
LIMIT {{limit:num=20}};
