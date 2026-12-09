-- title: 조치 · 인덱스 재빌드 (REINDEX CONCURRENTLY)
-- param: index 스키마.인덱스 이름
-- 테이블을 막지 않지만 오래 걸림. 트랜잭션 블록 안에서는 실행 불가
-- 진행 상황은 '인덱스 · 생성/REINDEX 진행 상황', 실패 시 '인덱스 · 깨진(INVALID) 인덱스' 확인
REINDEX INDEX CONCURRENTLY {{index}};
