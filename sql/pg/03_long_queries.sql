-- title: 오래 실행 중인 쿼리 (10초 이상)
SELECT pid, usename, datname, client_addr,
       date_trunc('second', now() - query_start) AS duration, wait_event_type, wait_event,
       left(regexp_replace(query, '\s+', ' ', 'g'), 150) AS query
FROM pg_stat_activity
WHERE state = 'active' AND now() - query_start > interval '10 seconds' AND pid <> pg_backend_pid()
ORDER BY duration DESC;
