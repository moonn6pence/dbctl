-- title: DB(스키마)별 크기
SELECT table_schema AS db,
       COUNT(*) AS tables,
       ROUND(SUM(data_length) / 1024 / 1024, 1) AS data_mb,
       ROUND(SUM(index_length) / 1024 / 1024, 1) AS index_mb,
       ROUND(SUM(data_length + index_length) / 1024 / 1024, 1) AS total_mb
FROM information_schema.TABLES
WHERE table_schema NOT IN ('information_schema', 'performance_schema', 'sys', 'mysql')
GROUP BY table_schema
ORDER BY total_mb DESC;
