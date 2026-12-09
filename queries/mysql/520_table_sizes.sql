-- title: 크기 · DB(스키마) 안의 큰 테이블
-- param: db    DB(스키마) 이름
-- param: limit 표시 개수
SELECT table_name, engine, table_rows AS est_rows,
       ROUND(data_length / 1024 / 1024, 1)  AS data_mb,
       ROUND(index_length / 1024 / 1024, 1) AS index_mb
FROM information_schema.TABLES
WHERE table_schema = {{db:str}}
ORDER BY data_length + index_length DESC
LIMIT {{limit:num=20}};
