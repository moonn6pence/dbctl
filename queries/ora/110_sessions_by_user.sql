-- title: 세션 · 특정 사용자의 세션
-- param: user 조회할 사용자
SELECT sid, serial#, status, machine, SUBSTR(program, 1, 30) AS program, sql_id, last_call_et AS sec, event
FROM v$session
WHERE username = UPPER({{user:str}})
ORDER BY last_call_et DESC;
