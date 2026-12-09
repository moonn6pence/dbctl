-- title: 오브젝트 · UNLOGGED 테이블·시퀀스
-- UNLOGGED 는 WAL 을 안 남겨 빠르지만, 장애 후 재시작하면 비워지고 복제본(Read Replica)에는 데이터가 없음
SELECT n.nspname AS schema_name,
       c.relname AS object_name,
       CASE c.relkind WHEN 'r' THEN 'table' WHEN 'p' THEN 'partitioned table' WHEN 'S' THEN 'sequence' END AS object_type,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relpersistence = 'u'
  AND c.relkind IN ('r', 'p', 'S')
ORDER BY 1, 2;
