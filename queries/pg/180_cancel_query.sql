-- title: 조치 · 실행 중인 쿼리 취소 (pg_cancel_backend)
-- param: pid 취소할 세션 pid
-- 쿼리만 취소하고 세션은 유지. 안 되면 '조치 · 세션 강제 종료'
SELECT pid, usename, state, pg_cancel_backend(pid) AS cancelled
FROM pg_stat_activity
WHERE pid = {{pid:num}};
