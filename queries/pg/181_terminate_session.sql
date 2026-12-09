-- title: 조치 · 세션 강제 종료 (pg_terminate_backend)
-- param: pid 종료할 세션 pid
-- 세션을 끊고 진행 중인 트랜잭션은 롤백됨
SELECT pid, usename, state, pg_terminate_backend(pid) AS terminated
FROM pg_stat_activity
WHERE pid = {{pid:num}};
