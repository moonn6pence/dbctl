-- title: 세션 · 오래 끝나지 않은 트랜잭션·쿼리 (커넥션 누수 의심)
-- param: minutes 이 시간(분)보다 오래된 트랜잭션·쿼리
-- state 읽는 법
--   idle in transaction : 트랜잭션을 연 채 놀고 있음 → 앱이 커밋/롤백 없이 커넥션을 풀에 안 돌려준 경우가 많음 (누수)
--   active              : 쿼리가 실제로 오래 실행 중
-- 정리가 필요하면 '조치 · 세션 강제 종료' 쿼리 사용
SELECT pid, usename, application_name AS app, client_addr, state,
       date_trunc('second', now() - xact_start)   AS xact_age,
       date_trunc('second', now() - query_start)  AS query_age,
       date_trunc('second', now() - state_change) AS state_age,
       wait_event_type || ':' || wait_event       AS waiting,
       left(regexp_replace(query, '\s+', ' ', 'g'), 120) AS last_query
FROM pg_stat_activity
WHERE backend_type = 'client backend'
  AND pid <> pg_backend_pid()
  AND state <> 'idle'
  AND now() - coalesce(xact_start, query_start) > {{minutes:num=5}} * interval '1 minute'
ORDER BY coalesce(xact_start, query_start);
