-- title: 권한 · 테이블별 권한 보유자 (누가 무슨 권한을 받았나)
-- param: schemas 스키마
-- param: table   테이블 이름 패턴 (% = 전체)
-- * = WITH GRANT OPTION. GRANT 한 적 없는 객체(소유자만 권한)는 안 나옴
SELECT n.nspname                   AS schema_name,
       c.relname                   AS object_name,
       pg_get_userbyid(c.relowner) AS owner,
       CASE a.grantee WHEN 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END AS grantee,
       string_agg(a.privilege_type || CASE WHEN a.is_grantable THEN '*' ELSE '' END, ', '
                  ORDER BY a.privilege_type) AS privileges
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL aclexplode(c.relacl) AS a
WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f', 'S')
  AND n.nspname IN ({{schemas:list}})
  AND c.relname LIKE {{table:str=%}}
GROUP BY 1, 2, 3, 4
ORDER BY 1, 2, 4;
