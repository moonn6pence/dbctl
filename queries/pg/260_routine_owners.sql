-- title: 권한 · 함수·프로시저 소유자와 실행 권한
-- param: pattern 함수 이름 패턴 (예: fn_%, % = 전체)
-- acl 이 (기본) 이면 소유자 + PUBLIC EXECUTE
SELECT n.nspname                                 AS schema_name,
       p.proname                                 AS name,
       pg_get_function_identity_arguments(p.oid) AS args,
       CASE p.prokind WHEN 'f' THEN 'function' WHEN 'p' THEN 'procedure'
                      WHEN 'a' THEN 'aggregate' WHEN 'w' THEN 'window' END AS kind,
       pg_get_userbyid(p.proowner)               AS owner,
       p.prosecdef                               AS security_definer,
       coalesce(array_to_string(p.proacl, ', '), '(기본)') AS acl
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE p.proname LIKE {{pattern:str=%}}
  AND n.nspname NOT IN ('pg_catalog', 'information_schema')
ORDER BY 1, 2;
