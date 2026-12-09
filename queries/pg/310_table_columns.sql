-- title: 오브젝트 · 테이블 컬럼 정의 (타입·NULL·기본값·PK/FK·코멘트)
-- param: schemas 스키마
-- param: table   테이블 이름 패턴 (% = 전체)
SELECT n.nspname                                   AS schema_name,
       c.relname                                   AS table_name,
       a.attnum                                    AS pos,
       a.attname                                   AS column_name,
       format_type(a.atttypid, a.atttypmod)        AS data_type,
       NOT a.attnotnull                            AS nullable,
       pg_get_expr(d.adbin, d.adrelid)             AS default_value,
       EXISTS (SELECT 1 FROM pg_constraint k
                WHERE k.conrelid = c.oid AND k.contype = 'p' AND a.attnum = ANY (k.conkey)) AS pk,
       (SELECT string_agg(k.confrelid::regclass::text, ', ')
          FROM pg_constraint k
         WHERE k.conrelid = c.oid AND k.contype = 'f' AND a.attnum = ANY (k.conkey))   AS fk_ref,
       col_description(c.oid, a.attnum)            AS column_comment,
       obj_description(c.oid, 'pg_class')          AS table_comment
FROM pg_attribute a
JOIN pg_class c     ON c.oid = a.attrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
WHERE a.attnum > 0
  AND NOT a.attisdropped
  AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
  AND n.nspname IN ({{schemas:list}})
  AND c.relname LIKE {{table:str=%}}
ORDER BY 1, 2, 3;
