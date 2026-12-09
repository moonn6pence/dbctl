-- title: 크기 · DB(스키마)별 용량 산정 (데이터/인덱스/여유 공간/합계, 전체 대비 비율)
-- param: dbs DB 이름 (% 하나만 넣으면 사용자 DB 전체)
-- information_schema 통계 기준 추정치 (InnoDB 는 table_rows·크기가 근사값, 정확히 보려면 ANALYZE TABLE)
-- data_free = 테이블 안의 재사용 가능한 빈 공간 (OPTIMIZE TABLE 로 회수 가능한 크기의 참고값)
-- (MariaDB/MySQL 5.7 은 ROLLUP 과 ORDER BY 를 같이 못 써서 바깥에서 정렬)
-- pct_of_instance 의 분모 = 인스턴스 전체 (시스템 DB 포함). 마지막 줄 (합계) = 조회한 DB 전체. 시스템 DB(mysql, sys, *_schema)는 % 일 때 제외
SELECT *
FROM (
    SELECT COALESCE(table_schema, '(합계)')                              AS database_name,
           COUNT(*)                                                     AS tables,
           SUM(table_rows)                                              AS est_rows,
           ROUND(SUM(data_length)  / 1024 / 1024, 1)                    AS data_mb,
           ROUND(SUM(index_length) / 1024 / 1024, 1)                    AS index_mb,
           ROUND(SUM(data_free)    / 1024 / 1024, 1)                    AS free_mb,
           ROUND(SUM(data_length + index_length) / 1024 / 1024, 1)      AS total_mb,
           ROUND(SUM(data_length + index_length) / 1024 / 1024 / 1024, 2) AS total_gb,
           ROUND(100 * SUM(data_length + index_length) /
                 NULLIF((SELECT SUM(data_length + index_length) FROM information_schema.TABLES
                          WHERE table_type = 'BASE TABLE'), 0), 1)    AS pct_of_instance
    FROM information_schema.TABLES
    WHERE table_type = 'BASE TABLE'
      AND (('%' IN ({{dbs:list=%}})
            AND table_schema NOT IN ('mysql', 'sys', 'information_schema', 'performance_schema'))
           OR table_schema IN ({{dbs:list}}))
    GROUP BY table_schema WITH ROLLUP
) t
ORDER BY database_name = '(합계)', total_mb DESC;
