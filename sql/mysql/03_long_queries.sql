-- title: 오래 실행 중인 쿼리 (10초 이상)
SELECT ID, USER, SUBSTRING_INDEX(HOST, ':', 1) AS CLIENT, DB, TIME AS SEC, STATE,
       LEFT(REPLACE(REPLACE(INFO, '\n', ' '), '\t', ' '), 150) AS QUERY
FROM information_schema.PROCESSLIST
WHERE COMMAND NOT IN ('Sleep', 'Binlog Dump', 'Binlog Dump GTID', 'Daemon')
  AND TIME >= 10 AND ID <> CONNECTION_ID()
ORDER BY TIME DESC;
