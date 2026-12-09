-- title: 컬럼 이름으로 테이블 찾기 (현재 DB)
-- param: pattern 컬럼 이름 패턴 (% 사용 가능, 대소문자 무시)
SELECT table_schema, table_name, column_name, data_type
FROM information_schema.columns
WHERE column_name ILIKE {{pattern:str}}
  AND table_schema NOT IN ('pg_catalog', 'information_schema')
ORDER BY 1, 2, 3;
