-- title: 세션 요약 (사용자 / 머신 / 상태별 개수)
COLUMN username FORMAT A25
COLUMN machine  FORMAT A35
COLUMN status   FORMAT A10
SELECT username, machine, status, COUNT(*) AS cnt, MAX(last_call_et) AS max_idle_or_run_sec
FROM v$session
WHERE type = 'USER'
GROUP BY username, machine, status
ORDER BY cnt DESC;
