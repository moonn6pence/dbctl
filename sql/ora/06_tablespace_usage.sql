-- title: 테이블스페이스 사용률
COLUMN tablespace_name FORMAT A30
SELECT m.tablespace_name,
       ROUND(m.used_space * t.block_size / 1024 / 1024) AS used_mb,
       ROUND(m.tablespace_size * t.block_size / 1024 / 1024) AS max_mb,
       ROUND(m.used_percent, 1) AS used_pct
FROM dba_tablespace_usage_metrics m
JOIN dba_tablespaces t ON t.tablespace_name = m.tablespace_name
ORDER BY m.used_percent DESC;
