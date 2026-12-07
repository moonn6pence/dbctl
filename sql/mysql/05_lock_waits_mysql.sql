-- title: 락 대기 (누가 누구를 막고 있는지)
-- engine: mysql
SELECT waiting_pid, wait_age_secs, LEFT(waiting_query, 80) AS waiting_query,
       blocking_pid, LEFT(blocking_query, 80) AS blocking_query, locked_table
FROM sys.innodb_lock_waits
ORDER BY wait_age_secs DESC;
