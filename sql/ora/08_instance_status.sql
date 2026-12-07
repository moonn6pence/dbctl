-- title: 인스턴스 / DB 상태 (역할, 오픈 모드, 가동시간)
COLUMN name  FORMAT A20
COLUMN value FORMAT A60
SELECT 'instance_name' AS name, instance_name AS value FROM v$instance
UNION ALL SELECT 'host_name', host_name FROM v$instance
UNION ALL SELECT 'version', version FROM v$instance
UNION ALL SELECT 'status', status FROM v$instance
UNION ALL SELECT 'startup_time', TO_CHAR(startup_time, 'YYYY-MM-DD HH24:MI:SS') FROM v$instance
UNION ALL SELECT 'uptime_days', TO_CHAR(ROUND(SYSDATE - startup_time, 1)) FROM v$instance
UNION ALL SELECT 'db_name', name FROM v$database
UNION ALL SELECT 'database_role', database_role FROM v$database
UNION ALL SELECT 'open_mode', open_mode FROM v$database
UNION ALL SELECT 'log_mode', log_mode FROM v$database
UNION ALL SELECT 'protection_mode', protection_mode FROM v$database
UNION ALL SELECT 'characterset', value FROM nls_database_parameters WHERE parameter = 'NLS_CHARACTERSET';
