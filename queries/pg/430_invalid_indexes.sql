-- title: 인덱스 · 깨진(INVALID) 인덱스와 조치 SQL
-- 인덱스 생성/REINDEX CONCURRENTLY 가 중간에 실패하면 INVALID 로 남음
--   이름이 _ccnew 로 끝나면 REINDEX CONCURRENTLY 가 남긴 임시 인덱스 → 지우고 원래 인덱스를 다시 REINDEX
SELECT n.nspname                                AS schema_name,
       t.relname                                AS table_name,
       c.relname                                AS index_name,
       pg_size_pretty(pg_relation_size(c.oid))  AS index_size,
       CASE WHEN c.relname ~ '_ccnew[0-9]*$'
            THEN format('DROP INDEX CONCURRENTLY %I.%I;', n.nspname, c.relname)
            ELSE format('REINDEX INDEX CONCURRENTLY %I.%I;', n.nspname, c.relname)
       END                                      AS fix_sql
FROM pg_index x
JOIN pg_class c     ON c.oid = x.indexrelid
JOIN pg_class t     ON t.oid = x.indrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE NOT x.indisvalid
ORDER BY 1, 2, 3;
