-- title: 성능 · shared_buffers 를 많이 차지한 테이블·인덱스 (pg_buffercache)
-- param: limit 표시 개수
-- pg_buffercache 확장 필요 (CREATE EXTENSION pg_buffercache). 버퍼 전체를 훑으므로 운영 중에는 가끔만
SELECT n.nspname                                                   AS schema_name,
       c.relname                                                   AS object_name,
       count(*)                                                    AS buffers,
       pg_size_pretty(count(*) * current_setting('block_size')::bigint) AS cached_size,
       round(100.0 * count(*) / (SELECT setting::bigint FROM pg_settings WHERE name = 'shared_buffers'), 1) AS pct_of_shared_buffers,
       round(100.0 * count(*) FILTER (WHERE b.relforknumber = 0) * current_setting('block_size')::bigint
             / nullif(pg_relation_size(c.oid), 0), 1)            AS pct_of_object_cached,
       round(avg(b.usagecount), 1)                                 AS avg_usagecount
FROM pg_buffercache b
JOIN pg_class c     ON b.relfilenode = pg_relation_filenode(c.oid)
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE b.reldatabase IN (0, (SELECT oid FROM pg_database WHERE datname = current_database()))
GROUP BY n.nspname, c.oid, c.relname
ORDER BY count(*) DESC
LIMIT {{limit:num=30}};
