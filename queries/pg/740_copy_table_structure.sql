-- title: 템플릿 · 테이블 구조 복사 (데이터 제외)
-- param: new_table    새 스키마.테이블
-- param: source_table 원본 스키마.테이블
-- 컬럼·기본값·NOT NULL·CHECK·인덱스·코멘트까지 복사. FK 와 권한은 복사 안 됨
CREATE TABLE {{new_table}} (LIKE {{source_table}} INCLUDING ALL);
