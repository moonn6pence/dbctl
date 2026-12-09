-- title: 인덱스 · 테이블의 인덱스 정의·크기·사용 횟수
-- param: table 테이블 이름 패턴 (% 사용 가능)
SELECT i.schemaname,
       i.tablename,
       i.indexname,
       pg_size_pretty(pg_relation_size(format('%I.%I', i.schemaname, i.indexname)::regclass)) AS index_size,
       s.idx_scan,
       i.indexdef
FROM pg_indexes i
LEFT JOIN pg_stat_all_indexes s ON s.schemaname = i.schemaname AND s.indexrelname = i.indexname
WHERE i.tablename LIKE {{table:str}}
  AND i.schemaname NOT IN ('pg_catalog', 'information_schema')
ORDER BY 1, 2, 3;
