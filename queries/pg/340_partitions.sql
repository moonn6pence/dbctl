-- title: 오브젝트 · 파티션 테이블 구조 (부모 → 파티션, 범위, 크기)
-- param: parent 부모 테이블 이름 패턴 (% = 전체)
-- 파티션 인덱스는 제외하고 테이블만. has_sub_partitions = 하위 파티션이 또 있음
SELECT pn.nspname || '.' || p.relname                AS parent_table,
       cn.nspname || '.' || c.relname                AS partition_name,
       pg_get_expr(c.relpartbound, c.oid)            AS bound,
       c.relkind = 'p'                               AS has_sub_partitions,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size
FROM pg_inherits i
JOIN pg_class p      ON p.oid = i.inhparent
JOIN pg_namespace pn ON pn.oid = p.relnamespace
JOIN pg_class c      ON c.oid = i.inhrelid
JOIN pg_namespace cn ON cn.oid = c.relnamespace
WHERE p.relkind = 'p'
  AND p.relname LIKE {{parent:str=%}}
ORDER BY 1, 2;
