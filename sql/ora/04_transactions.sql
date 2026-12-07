-- title: 열린 트랜잭션 (오래된 순)
COLUMN username FORMAT A20
COLUMN machine  FORMAT A25
COLUMN start_time FORMAT A20
COLUMN status   FORMAT A10
SELECT s.sid, s.serial#, s.username, s.machine, s.status, t.start_time,
       ROUND((SYSDATE - t.start_date) * 86400) AS age_sec,
       t.used_ublk AS undo_blocks, t.used_urec AS undo_records
FROM v$transaction t
JOIN v$session s ON s.saddr = t.ses_addr
ORDER BY t.start_date;
