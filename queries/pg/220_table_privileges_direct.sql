-- title: 권한 · 테이블·시퀀스 권한 - 직접 부여된 것 (GRANT 기준)
-- param: user     조회할 사용자 또는 롤
-- param: kinds    객체 종류 (r 테이블, p 파티션 부모, v 뷰, m 구체화 뷰, f 외부 테이블, S 시퀀스)
-- param: schemas  사용자 스키마 (pg_catalog, information_schema 는 항상 포함)
-- 롤을 통해 받은 권한은 안 나옴 → '실제 사용 가능' 쿼리 사용
SELECT n.nspname        AS schema_name,
       c.relname        AS object_name,
       CASE c.relkind
            WHEN 'r' THEN 'table'
            WHEN 'p' THEN 'partitioned table'
            WHEN 'v' THEN 'view'
            WHEN 'm' THEN 'materialized view'
            WHEN 'f' THEN 'foreign table'
            WHEN 'S' THEN 'sequence'
       END              AS object_type,
       a.privilege_type,
       grantor.rolname  AS grantor,
       a.is_grantable
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL aclexplode(c.relacl) AS a
JOIN pg_roles grantee ON grantee.oid = a.grantee
JOIN pg_roles grantor ON grantor.oid = a.grantor
WHERE grantee.rolname = {{user:str}}
  AND c.relkind IN ({{kinds:list=r,p,v,m,f,S}})
  AND n.nspname IN ('pg_catalog', 'information_schema', {{schemas:list}})
ORDER BY 1, 2, 4;
