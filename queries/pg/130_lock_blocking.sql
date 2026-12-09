-- title: 락 · 대기 중인 세션과 막고 있는 세션
-- 막고 있는 쪽(blocking_state)이 'idle in transaction' 이면 앱이 트랜잭션을 안 끝낸 것
SELECT w.pid                                         AS waiting_pid,
       w.usename                                     AS waiting_user,
       date_trunc('second', now() - w.query_start)   AS waiting_for,
       left(regexp_replace(w.query, '\s+', ' ', 'g'), 80) AS waiting_query,
       b.pid                                         AS blocking_pid,
       b.usename                                     AS blocking_user,
       b.state                                       AS blocking_state,
       date_trunc('second', now() - b.xact_start)    AS blocking_xact_age,
       left(regexp_replace(b.query, '\s+', ' ', 'g'), 80) AS blocking_query
FROM pg_stat_activity w
CROSS JOIN LATERAL unnest(pg_blocking_pids(w.pid)) AS bp(pid)
JOIN pg_stat_activity b ON b.pid = bp.pid
ORDER BY waiting_for DESC;
