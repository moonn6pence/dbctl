-- title: 크기 · 스키마별 용량 산정 (테이블/TOAST/인덱스/합계, DB 대비 비율)
-- param: schemas 스키마 (% 하나만 넣으면 사용자 스키마 전체)
-- 테이블·구체화 뷰 기준 합계. 파티션은 각 파티션 크기가 더해짐
-- toast_etc = TOAST + FSM/VM, est_rows = 통계 기준 추정 행 수 (ANALYZE 전이면 부정확)
-- 마지막 줄 (합계) = 조회한 스키마 전체, pct_of_db 의 분모는 현재 DB 전체 크기 (시스템 카탈로그 포함)
WITH rel AS (
    SELECT n.nspname                                            AS schema_name,
           pg_relation_size(c.oid)                              AS table_bytes,
           pg_table_size(c.oid) - pg_relation_size(c.oid)       AS toast_bytes,
           pg_indexes_size(c.oid)                               AS index_bytes,
           pg_total_relation_size(c.oid)                        AS total_bytes,
           greatest(c.reltuples, 0)                             AS est_rows
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relkind IN ('r', 'm')
      AND n.nspname NOT LIKE 'pg\_toast%'
      AND n.nspname NOT LIKE 'pg\_temp%'
      AND NOT c.relisshared
      AND (('%' IN ({{schemas:list=%}}) AND n.nspname NOT IN ('pg_catalog', 'information_schema'))
           OR n.nspname IN ({{schemas:list}}))
),
agg AS (
    SELECT coalesce(schema_name, '(합계)') AS schema_name,
           grouping(schema_name)           AS is_total,
           count(*)                        AS tables,
           sum(est_rows)::bigint           AS est_rows,
           sum(table_bytes)                AS table_bytes,
           sum(toast_bytes)                AS toast_bytes,
           sum(index_bytes)                AS index_bytes,
           sum(total_bytes)                AS total_bytes
    FROM rel
    GROUP BY ROLLUP (schema_name)
)
SELECT schema_name,
       tables,
       est_rows,
       pg_size_pretty(table_bytes)  AS table_data,
       pg_size_pretty(toast_bytes)  AS toast_etc,
       pg_size_pretty(index_bytes)  AS indexes,
       pg_size_pretty(total_bytes)  AS total,
       round(100.0 * total_bytes / pg_database_size(current_database()), 1) AS pct_of_db,
       pg_size_pretty(pg_database_size(current_database()))                 AS db_size
FROM agg
ORDER BY is_total, total_bytes DESC;
