-- title: 락 대기 (누가 누구를 막고 있는지)
-- engine: mariadb
SELECT r.trx_mysql_thread_id AS waiting_thread,
       TIMESTAMPDIFF(SECOND, r.trx_wait_started, NOW()) AS wait_sec,
       LEFT(r.trx_query, 80) AS waiting_query,
       b.trx_mysql_thread_id AS blocking_thread,
       LEFT(b.trx_query, 80) AS blocking_query
FROM information_schema.INNODB_LOCK_WAITS w
JOIN information_schema.INNODB_TRX r ON r.trx_id = w.requesting_trx_id
JOIN information_schema.INNODB_TRX b ON b.trx_id = w.blocking_trx_id
ORDER BY wait_sec DESC;
