-- title: 실행 중인 세션 (ACTIVE, 사용자 세션)
COLUMN username FORMAT A20
COLUMN machine  FORMAT A25
COLUMN program  FORMAT A25
COLUMN event    FORMAT A30
COLUMN sql_text FORMAT A100
SELECT s.sid, s.serial#, s.username, s.machine, SUBSTR(s.program, 1, 25) AS program,
       s.sql_id, s.event, s.last_call_et AS sec,
       SUBSTR(REPLACE(REPLACE(q.sql_text, CHR(10), ' '), CHR(13), ' '), 1, 100) AS sql_text
FROM v$session s
LEFT JOIN v$sql q ON q.sql_id = s.sql_id AND q.child_number = s.sql_child_number
WHERE s.status = 'ACTIVE' AND s.type = 'USER' AND s.sid <> SYS_CONTEXT('USERENV', 'SID')
ORDER BY s.last_call_et DESC;
