-- title: 열린 트랜잭션 (오래된 순)
SELECT trx_id, trx_state, trx_started,
       TIMESTAMPDIFF(SECOND, trx_started, NOW()) AS age_sec,
       trx_mysql_thread_id AS thread_id, trx_rows_locked, trx_rows_modified,
       LEFT(REPLACE(trx_query, '\n', ' '), 100) AS query
FROM information_schema.INNODB_TRX
ORDER BY trx_started;
