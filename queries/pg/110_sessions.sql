-- title: 세션 · 세션 목록 (사용자·애플리케이션 필터)
-- param: user  사용자 이름 패턴 (% = 전체)
-- param: app   application_name 패턴 (% = 전체, psql 만 보려면 psql)
SELECT pid, usename, application_name AS app, client_addr, state,
       wait_event_type || ':' || wait_event        AS waiting,
       date_trunc('second', now() - backend_start) AS conn_age,
       date_trunc('second', now() - xact_start)    AS xact_age,
       date_trunc('second', now() - state_change)  AS state_age,
       left(regexp_replace(query, '\s+', ' ', 'g'), 100) AS query
FROM pg_stat_activity
WHERE backend_type = 'client backend'
  AND pid <> pg_backend_pid()
  AND usename LIKE {{user:str=%}}
  AND coalesce(application_name, '') LIKE {{app:str=%}}
ORDER BY state, xact_start NULLS LAST;
