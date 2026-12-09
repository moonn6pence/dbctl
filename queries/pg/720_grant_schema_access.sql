-- title: 템플릿 · 스키마 사용 권한 부여 세트 (접속·테이블·시퀀스·앞으로 만들 객체)
-- param: database DB 이름
-- param: schema   스키마
-- param: user     권한 받을 사용자/롤
-- param: privs    테이블 권한 (읽기 전용이면 SELECT)
-- param: owner    앞으로 테이블을 만들 롤 (보통 앱 소유 계정)
-- 기존 객체는 GRANT ... ON ALL, 새로 만들 객체는 ALTER DEFAULT PRIVILEGES 로 따로 줘야 함
-- 기본 권한은 FOR ROLE 에 쓴 owner 가 만드는 객체에만 적용됨 (받는 사용자 이름을 쓰면 효과 없음)
GRANT CONNECT ON DATABASE {{database}} TO {{user}};
GRANT USAGE ON SCHEMA {{schema}} TO {{user}};
GRANT {{privs=SELECT, INSERT, UPDATE, DELETE}} ON ALL TABLES IN SCHEMA {{schema}} TO {{user}};
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA {{schema}} TO {{user}};
ALTER DEFAULT PRIVILEGES FOR ROLE {{owner}} IN SCHEMA {{schema}} GRANT {{privs}} ON TABLES TO {{user}};
ALTER DEFAULT PRIVILEGES FOR ROLE {{owner}} IN SCHEMA {{schema}} GRANT USAGE, SELECT ON SEQUENCES TO {{user}};
