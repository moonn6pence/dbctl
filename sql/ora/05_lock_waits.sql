-- title: 락 대기 (누가 누구를 막고 있는지)
COLUMN waiting_user  FORMAT A20
COLUMN blocking_user FORMAT A20
COLUMN event         FORMAT A35
COLUMN waiting_sql   FORMAT A80
SELECT w.sid AS waiting_sid, w.username AS waiting_user, w.event,
       w.seconds_in_wait AS wait_sec,
       w.blocking_session AS blocking_sid, b.username AS blocking_user, b.status AS blocking_status,
       SUBSTR(REPLACE(q.sql_text, CHR(10), ' '), 1, 80) AS waiting_sql
FROM v$session w
LEFT JOIN v$session b ON b.sid = w.blocking_session
LEFT JOIN v$sql q ON q.sql_id = w.sql_id AND q.child_number = w.sql_child_number
WHERE w.blocking_session IS NOT NULL
ORDER BY w.seconds_in_wait DESC;
