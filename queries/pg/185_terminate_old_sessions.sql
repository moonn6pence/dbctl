-- title: 조치 · 오래된 세션 일괄 강제 종료
-- param: state   종료할 상태 (active | idle in transaction)
-- param: minutes 이 상태로 머문 시간(분)
-- param: user    사용자 이름 패턴 (% = 전체)
-- 먼저 '세션 · 오래 끝나지 않은 트랜잭션·쿼리' 로 대상을 확인하세요. 진행 중 트랜잭션은 롤백됩니다.
SELECT pid, usename, application_name AS app, state,
       date_trunc('second', now() - state_change) AS state_age,
       pg_terminate_backend(pid) AS terminated
FROM pg_stat_activity
WHERE backend_type = 'client backend'
  AND pid <> pg_backend_pid()
  AND state = {{state:str=active}}
  AND usename LIKE {{user:str=%}}
  AND now() - state_change > {{minutes:num=10}} * interval '1 minute';
