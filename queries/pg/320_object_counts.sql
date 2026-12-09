-- title: 오브젝트 · 스키마별 오브젝트 개수 (테이블·뷰·인덱스·시퀀스·함수·트리거)
SELECT n.nspname AS schema_name, x.object_type, count(*) AS object_count
FROM (
    SELECT relnamespace AS nsp,
           CASE relkind WHEN 'r' THEN 'table' WHEN 'p' THEN 'partitioned table' WHEN 'v' THEN 'view'
                        WHEN 'm' THEN 'materialized view' WHEN 'i' THEN 'index' WHEN 'I' THEN 'partitioned index'
                        WHEN 'S' THEN 'sequence' WHEN 'f' THEN 'foreign table' END AS object_type
    FROM pg_class
    WHERE relkind IN ('r', 'p', 'v', 'm', 'i', 'I', 'S', 'f')
    UNION ALL
    SELECT pronamespace,
           CASE prokind WHEN 'f' THEN 'function' WHEN 'p' THEN 'procedure'
                        WHEN 'a' THEN 'aggregate' WHEN 'w' THEN 'window function' END
    FROM pg_proc
    UNION ALL
    SELECT c.relnamespace, 'trigger'
    FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
    WHERE NOT t.tgisinternal
) x
JOIN pg_namespace n ON n.oid = x.nsp
WHERE n.nspname NOT LIKE 'pg\_%'
  AND n.nspname <> 'information_schema'
GROUP BY 1, 2
ORDER BY 1, 2;
