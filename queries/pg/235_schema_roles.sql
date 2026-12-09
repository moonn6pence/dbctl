-- title: 권한 · 이 스키마를 쓸 수 있는 롤 (USAGE/CREATE)
-- param: schema 스키마 이름
-- 시스템 롤(pg_*, rds*)은 제외
SELECT r.rolname                                      AS role,
       r.rolcanlogin                                  AS can_login,
       has_schema_privilege(r.oid, n.oid, 'USAGE')    AS can_usage,
       has_schema_privilege(r.oid, n.oid, 'CREATE')   AS can_create
FROM pg_namespace n
CROSS JOIN pg_roles r
WHERE n.nspname = {{schema:str}}
  AND r.rolname NOT LIKE 'pg\_%'
  AND r.rolname NOT LIKE 'rds%'
  AND (has_schema_privilege(r.oid, n.oid, 'USAGE') OR has_schema_privilege(r.oid, n.oid, 'CREATE'))
ORDER BY 1;
