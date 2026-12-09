-- title: 권한 · 사용자 권한 (SHOW GRANTS)
-- param: user 조회할 사용자
-- param: host 접속 호스트 (모르면 아래 '사용자 계정 목록' 으로 확인)
SHOW GRANTS FOR {{user:str}}@{{host:str=%}};
