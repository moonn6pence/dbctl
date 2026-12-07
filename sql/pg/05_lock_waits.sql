-- title: 락 대기 (누가 누구를 막고 있는지)
SELECT a.pid AS waiting_pid, a.usename,
       date_trunc('second', now() - a.query_start) AS waiting,
       pg_blocking_pids(a.pid) AS blocking_pids,
       left(regexp_replace(a.query, '\s+', ' ', 'g'), 80) AS waiting_query,
       (SELECT left(regexp_replace(b.query, '\s+', ' ', 'g'), 80)
          FROM pg_stat_activity b WHERE b.pid = (pg_blocking_pids(a.pid))[1]) AS blocking_query
FROM pg_stat_activity a
WHERE cardinality(pg_blocking_pids(a.pid)) > 0
ORDER BY waiting DESC;
