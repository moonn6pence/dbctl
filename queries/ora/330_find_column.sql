-- title: 오브젝트 · 컬럼 이름으로 테이블 찾기
-- param: pattern 컬럼 이름 패턴 (% 사용 가능, 대소문자 무시)
SELECT owner, table_name, column_name, data_type
FROM dba_tab_columns
WHERE column_name LIKE UPPER({{pattern:str}})
  AND owner NOT IN ('SYS', 'SYSTEM', 'XDB', 'MDSYS', 'CTXSYS', 'ORDSYS', 'WMSYS', 'RDSADMIN')
ORDER BY 1, 2, 3;
