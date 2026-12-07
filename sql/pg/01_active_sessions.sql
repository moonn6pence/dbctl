-- title: 실행 중인 세션 (idle 제외)
SELECT pid, usename, datname, client_addr, state, wait_event_type, wait_event,
       date_trunc('second', now() - query_start) AS duration,
       left(regexp_replace(query, '\s+', ' ', 'g'), 100) AS query
FROM pg_stat_activity
WHERE state IS DISTINCT FROM 'idle' AND pid <> pg_backend_pid() AND backend_type = 'client backend'
ORDER BY query_start NULLS LAST;
