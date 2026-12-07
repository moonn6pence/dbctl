-- title: 큰 테이블 TOP 20
SELECT table_schema AS db, table_name, engine, table_rows AS est_rows,
       ROUND(data_length / 1024 / 1024, 1) AS data_mb,
       ROUND(index_length / 1024 / 1024, 1) AS index_mb,
       ROUND((data_length + index_length) / 1024 / 1024, 1) AS total_mb
FROM information_schema.TABLES
WHERE table_schema NOT IN ('information_schema', 'performance_schema', 'sys', 'mysql')
ORDER BY data_length + index_length DESC
LIMIT 20;
