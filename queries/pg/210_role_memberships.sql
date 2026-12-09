-- title: 권한 · 롤 멤버십 (사용자가 받은 롤 / 그 롤을 받은 사용자)
-- param: name 사용자 또는 롤 이름 (% = 전체 관계)
-- 사용자 이름을 넣으면 받은 롤, 롤 이름을 넣으면 그 롤의 멤버가 나옴
-- member_inherits = false 면 SET ROLE 해야만 롤 권한이 적용됨
SELECT member.rolname     AS member,
       granted.rolname    AS granted_role,
       CASE WHEN member.rolname LIKE {{name:str=%}} THEN '받은 롤' ELSE '이 롤의 멤버' END AS relation,
       m.admin_option,
       member.rolinherit  AS member_inherits,
       grantor.rolname    AS grantor
FROM pg_auth_members m
JOIN pg_roles member  ON member.oid  = m.member
JOIN pg_roles granted ON granted.oid = m.roleid
LEFT JOIN pg_roles grantor ON grantor.oid = m.grantor
WHERE member.rolname LIKE {{name:str=%}}
   OR granted.rolname LIKE {{name:str=%}}
ORDER BY 1, 2;
