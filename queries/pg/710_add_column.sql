-- title: 템플릿 · 컬럼 추가 + 코멘트
-- param: table   스키마.테이블
-- param: column  새 컬럼 이름
-- param: type    타입 (예: varchar(100), numeric(10,2), timestamptz)
-- param: comment 컬럼 코멘트
ALTER TABLE {{table}} ADD COLUMN {{column}} {{type}};
COMMENT ON COLUMN {{table}}.{{column}} IS {{comment:str}};
