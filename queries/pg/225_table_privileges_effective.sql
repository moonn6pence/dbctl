-- title: 권한 · 테이블·시퀀스 권한 - 실제 사용 가능 (롤 상속·PUBLIC 포함)
-- param: user     조회할 사용자 또는 롤
-- param: schemas  스키마
-- 소유자·롤 멤버십·PUBLIC 으로 받은 권한까지 포함한 결과. 권한이 하나도 없는 객체는 안 나옴
SELECT n.nspname AS schema_name,
       c.relname AS object_name,
       CASE c.relkind
            WHEN 'S' THEN 'sequence'
            WHEN 'v' THEN 'view'
            WHEN 'm' THEN 'materialized view'
            WHEN 'p' THEN 'partitioned table'
            WHEN 'f' THEN 'foreign table'
            ELSE 'table'
       END AS object_type,
       string_agg(p.priv, ', ' ORDER BY p.ord) AS privileges
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL (
    SELECT t.priv, t.ord
    FROM unnest(CASE WHEN c.relkind = 'S' THEN ARRAY['USAGE', 'SELECT', 'UPDATE']
                     ELSE ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']
                END) WITH ORDINALITY AS t(priv, ord)
    WHERE CASE WHEN c.relkind = 'S' THEN has_sequence_privilege({{user:str}}, c.oid, t.priv)
               ELSE has_table_privilege({{user:str}}, c.oid, t.priv)
          END
) p
WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f', 'S')
  AND n.nspname IN ({{schemas:list}})
GROUP BY 1, 2, 3
ORDER BY 1, 2;
