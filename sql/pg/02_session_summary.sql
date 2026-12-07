-- title: 세션 요약 (사용자 / DB / 상태별 개수)
SELECT usename, datname, client_addr, state, count(*) AS cnt
FROM pg_stat_activity
WHERE backend_type = 'client backend'
GROUP BY usename, datname, client_addr, state
ORDER BY cnt DESC;
