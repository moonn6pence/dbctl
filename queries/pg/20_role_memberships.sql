-- title: 사용자가 속한 롤 (상속 포함 여부)
-- param: user 조회할 사용자
SELECT member.rolname  AS member,
       granted.rolname AS granted_role,
       a.admin_option,
       granted.rolinherit AS inherits
FROM pg_auth_members a
JOIN pg_roles member  ON member.oid  = a.member
JOIN pg_roles granted ON granted.oid = a.roleid
WHERE member.rolname = {{user:str}}
ORDER BY 2;
