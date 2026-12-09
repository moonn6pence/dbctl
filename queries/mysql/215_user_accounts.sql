-- title: 권한 · 사용자 계정 목록 (이름으로 찾기)
-- param: pattern 사용자 이름 패턴 (% 사용 가능)
SELECT user, host, plugin, account_locked, password_expired
FROM mysql.user
WHERE user LIKE {{pattern:str=%}}
ORDER BY user, host;
