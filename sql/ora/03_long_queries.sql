-- title: 오래 실행 중인 쿼리 (10초 이상)
COLUMN username FORMAT A20
COLUMN event    FORMAT A30
COLUMN sql_text FORMAT A150
SELECT s.sid, s.serial#, s.username, s.sql_id, s.last_call_et AS sec, s.event,
       SUBSTR(REPLACE(REPLACE(q.sql_text, CHR(10), ' '), CHR(13), ' '), 1, 150) AS sql_text
FROM v$session s
LEFT JOIN v$sql q ON q.sql_id = s.sql_id AND q.child_number = s.sql_child_number
WHERE s.status = 'ACTIVE' AND s.type = 'USER' AND s.last_call_et >= 10
  AND s.sid <> SYS_CONTEXT('USERENV', 'SID')
ORDER BY s.last_call_et DESC;
