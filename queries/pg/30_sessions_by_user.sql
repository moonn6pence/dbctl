-- title: 특정 사용자의 세션
-- param: user 조회할 사용자
SELECT pid, datname, client_addr, state,
       date_trunc('second', now() - backend_start) AS connected_for,
       date_trunc('second', now() - query_start)   AS query_age,
       left(regexp_replace(query, '\s+', ' ', 'g'), 100) AS query
FROM pg_stat_activity
WHERE usename = {{user:str}}
ORDER BY backend_start;
