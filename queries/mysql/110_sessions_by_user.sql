-- title: 세션 · 특정 사용자의 세션
-- param: user 조회할 사용자
SELECT ID, USER, SUBSTRING_INDEX(HOST, ':', 1) AS CLIENT, DB, COMMAND, TIME AS SEC, STATE,
       LEFT(INFO, 100) AS QUERY
FROM information_schema.PROCESSLIST
WHERE USER = {{user:str}}
ORDER BY TIME DESC;
