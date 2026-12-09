-- title: 오브젝트 · 트리거 목록 (상태·정의)
-- param: schemas 스키마
SELECT n.nspname         AS schema_name,
       c.relname         AS table_name,
       t.tgname          AS trigger_name,
       CASE t.tgenabled WHEN 'O' THEN 'enabled' WHEN 'D' THEN 'disabled'
                        WHEN 'R' THEN 'replica only' WHEN 'A' THEN 'always' END AS status,
       t.tgfoid::regproc AS function_name,
       pg_get_triggerdef(t.oid) AS definition
FROM pg_trigger t
JOIN pg_class c     ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE NOT t.tgisinternal
  AND n.nspname IN ({{schemas:list}})
ORDER BY 1, 2, 3;
