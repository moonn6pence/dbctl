-- title: 권한 · 스키마 권한 - 직접 부여 + 실제 사용 가능 (USAGE/CREATE)
-- param: user 조회할 사용자 또는 롤
-- can_* = 롤 상속·PUBLIC 포함 실제 권한, direct_grants = 이 사용자에게 직접 GRANT 된 것 (<- 부여자)
SELECT n.nspname                                          AS schema_name,
       pg_get_userbyid(n.nspowner)                        AS owner,
       has_schema_privilege({{user:str}}, n.oid, 'USAGE')  AS can_usage,
       has_schema_privilege({{user:str}}, n.oid, 'CREATE') AS can_create,
       (SELECT string_agg(a.privilege_type
                          || CASE WHEN a.is_grantable THEN ' (grant 가능)' ELSE '' END
                          || ' <- ' || pg_get_userbyid(a.grantor), ', ')
          FROM aclexplode(n.nspacl) AS a
         WHERE a.grantee = (SELECT oid FROM pg_roles WHERE rolname = {{user:str}})) AS direct_grants
FROM pg_namespace n
WHERE n.nspname NOT LIKE 'pg\_%'
  AND n.nspname <> 'information_schema'
ORDER BY 1;
