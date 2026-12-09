-- title: 권한 · 사용자에게 부여된 롤 / 시스템 권한
-- param: user 조회할 사용자
SELECT 'ROLE' AS kind, granted_role AS name, admin_option, default_role AS extra
FROM dba_role_privs WHERE grantee = UPPER({{user:str}})
UNION ALL
SELECT 'SYS PRIV', privilege, admin_option, NULL
FROM dba_sys_privs WHERE grantee = UPPER({{user:str}})
ORDER BY 1, 2;
