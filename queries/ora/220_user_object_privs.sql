-- title: 권한 · 사용자에게 직접 부여된 객체 권한
-- param: user 조회할 사용자
SELECT owner, table_name, privilege, grantable, grantor, type
FROM dba_tab_privs
WHERE grantee = UPPER({{user:str}})
ORDER BY owner, table_name, privilege;
