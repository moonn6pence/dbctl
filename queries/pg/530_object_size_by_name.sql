-- title: 크기 · 이름으로 객체 크기 찾기 (테이블·인덱스·시퀀스 등)
-- param: pattern 객체 이름 패턴 (% 사용 가능)
SELECT n.nspname AS schema_name,
       c.relname AS object_name,
       CASE c.relkind WHEN 'r' THEN '테이블' WHEN 'p' THEN '파티션 부모 테이블' WHEN 'i' THEN '인덱스'
                      WHEN 'I' THEN '파티션 부모 인덱스' WHEN 'S' THEN '시퀀스' WHEN 'v' THEN '뷰'
                      WHEN 'm' THEN '구체화 뷰' WHEN 't' THEN 'TOAST 테이블' WHEN 'f' THEN '외부 테이블'
                      WHEN 'c' THEN '복합 타입' END AS kind,
       c.relispartition                              AS is_partition,
       pg_size_pretty(pg_relation_size(c.oid))       AS size,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relname LIKE {{pattern:str}}
ORDER BY pg_total_relation_size(c.oid) DESC
LIMIT 100;
