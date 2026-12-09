-- title: 권한 · 기본 권한 (ALTER DEFAULT PRIVILEGES) 현황
-- param: grantee 권한 받는 롤 패턴 (% = 전체)
-- 기본 권한은 owner 롤이 '앞으로 만드는' 객체에만 적용됨
--   → 앱 계정이 테이블을 만든다면 FOR ROLE 앱계정 으로 설정해야 함
SELECT pg_get_userbyid(d.defaclrole) AS owner,
       coalesce(n.nspname, '(모든 스키마)') AS schema_name,
       CASE d.defaclobjtype
            WHEN 'r' THEN 'table'
            WHEN 'S' THEN 'sequence'
            WHEN 'f' THEN 'function'
            WHEN 'T' THEN 'type'
            WHEN 'n' THEN 'schema'
            ELSE d.defaclobjtype::text
       END AS object_type,
       CASE a.grantee WHEN 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END AS grantee,
       string_agg(a.privilege_type || CASE WHEN a.is_grantable THEN '*' ELSE '' END, ', '
                  ORDER BY a.privilege_type) AS privileges
FROM pg_default_acl d
LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
CROSS JOIN LATERAL aclexplode(d.defaclacl) AS a
WHERE CASE a.grantee WHEN 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END LIKE {{grantee:str=%}}
GROUP BY 1, 2, 3, 4
ORDER BY 1, 2, 3, 4;
