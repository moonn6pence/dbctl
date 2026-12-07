-- title: DB별 크기
SELECT datname AS db, pg_size_pretty(pg_database_size(datname)) AS size,
       numbackends AS connections
FROM pg_database d JOIN pg_stat_database s USING (datname)
WHERE NOT datistemplate
ORDER BY pg_database_size(datname) DESC;
