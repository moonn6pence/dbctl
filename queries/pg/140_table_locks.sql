-- title: 락 · 테이블별 락 보유·대기 현황
-- param: table 테이블 이름 패턴 (% = 전체)
-- param: app   application_name 패턴 (% = 전체, 내 psql 세션만: psql)
-- granted = false 인 행이 락을 기다리는 세션
SELECT c.relname AS table_name, l.locktype, l.mode, l.granted, l.pid,
       a.usename, a.application_name AS app, a.client_addr, a.state,
       date_trunc('second', now() - a.xact_start) AS xact_age,
       left(regexp_replace(a.query, '\s+', ' ', 'g'), 80) AS query
FROM pg_locks l
JOIN pg_class c ON c.oid = l.relation
JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN pg_stat_activity a ON a.pid = l.pid
WHERE l.database = (SELECT oid FROM pg_database WHERE datname = current_database())
  AND n.nspname NOT IN ('pg_catalog', 'information_schema')
  AND l.pid <> pg_backend_pid()
  AND c.relname LIKE {{table:str=%}}
  AND coalesce(a.application_name, '') LIKE {{app:str=%}}
ORDER BY l.granted, c.relname, l.pid;
