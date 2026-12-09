-- title: 크기 · 스키마 안 테이블별 크기 (테이블/TOAST/인덱스/전체)
-- param: schemas 스키마
-- param: limit   표시 개수
-- 파티션은 파티션별로 나옴 (부모 테이블은 크기 0 이라 제외)
SELECT n.nspname                                                        AS schema_name,
       c.relname                                                        AS table_name,
       c.reltuples::bigint                                              AS est_rows,
       pg_size_pretty(pg_relation_size(c.oid))                          AS table_only,
       pg_size_pretty(pg_table_size(c.oid) - pg_relation_size(c.oid))   AS toast_etc,
       pg_size_pretty(pg_indexes_size(c.oid))                           AS indexes,
       pg_size_pretty(pg_total_relation_size(c.oid))                    AS total
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r', 'm')
  AND n.nspname IN ({{schemas:list=public}})
ORDER BY pg_total_relation_size(c.oid) DESC
LIMIT {{limit:num=30}};
