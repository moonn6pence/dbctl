-- title: 오브젝트 · 컬럼 이름으로 테이블 찾기
-- param: pattern 컬럼 이름 패턴 (% 사용 가능)
SELECT table_schema, table_name, column_name, column_type
FROM information_schema.COLUMNS
WHERE column_name LIKE {{pattern:str}}
  AND table_schema NOT IN ('mysql', 'information_schema', 'performance_schema', 'sys')
ORDER BY 1, 2, 3;
