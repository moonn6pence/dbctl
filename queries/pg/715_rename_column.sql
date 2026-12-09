-- title: 템플릿 · 컬럼 이름 변경
-- param: table      스키마.테이블
-- param: column     현재 컬럼 이름
-- param: new_column 새 컬럼 이름
ALTER TABLE {{table}} RENAME COLUMN {{column}} TO {{new_column}};
