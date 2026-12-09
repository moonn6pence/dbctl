-- title: 오브젝트 · 시퀀스 현재값과 소진율
-- param: schemas 스키마
-- last_value 가 비어 있으면 아직 안 썼거나 조회 권한이 없음. used_pct 가 높으면 bigint 전환 검토
SELECT schemaname, sequencename, sequenceowner, data_type,
       last_value, increment_by, max_value, cycle,
       round(100.0 * last_value / max_value, 2) AS used_pct
FROM pg_sequences
WHERE schemaname IN ({{schemas:list}})
ORDER BY used_pct DESC NULLS LAST, 1, 2;
