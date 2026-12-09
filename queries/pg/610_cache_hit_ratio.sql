-- title: 성능 · 캐시 적중률 (전체 + 테이블별 디스크 읽기 많은 순)
-- param: limit 표시 개수
-- 첫 줄 (전체) 이 OLTP 기준 99% 이상이면 양호. 통계 초기화 이후 누적값
SELECT schemaname, table_name, from_disk, from_cache,
       round(100.0 * from_cache / nullif(from_disk + from_cache, 0), 2) AS cache_hit_pct
FROM (
    SELECT 0 AS ord, '(전체)' AS schemaname, '(전체)' AS table_name,
           sum(coalesce(heap_blks_read, 0) + coalesce(idx_blks_read, 0) + coalesce(toast_blks_read, 0) + coalesce(tidx_blks_read, 0)) AS from_disk,
           sum(coalesce(heap_blks_hit, 0)  + coalesce(idx_blks_hit, 0)  + coalesce(toast_blks_hit, 0)  + coalesce(tidx_blks_hit, 0))  AS from_cache
    FROM pg_statio_all_tables
    UNION ALL
    SELECT 1, schemaname, relname,
           coalesce(heap_blks_read, 0) + coalesce(idx_blks_read, 0) + coalesce(toast_blks_read, 0) + coalesce(tidx_blks_read, 0),
           coalesce(heap_blks_hit, 0)  + coalesce(idx_blks_hit, 0)  + coalesce(toast_blks_hit, 0)  + coalesce(tidx_blks_hit, 0)
    FROM pg_statio_all_tables
) t
WHERE from_disk + from_cache > 0
ORDER BY ord, from_disk DESC
LIMIT {{limit:num=30}};
