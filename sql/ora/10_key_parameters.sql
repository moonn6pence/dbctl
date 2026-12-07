-- title: 주요 파라미터
COLUMN name  FORMAT A30
COLUMN value FORMAT A50
SELECT name, value, isdefault
FROM v$parameter
WHERE name IN ('sga_target', 'sga_max_size', 'pga_aggregate_target', 'pga_aggregate_limit',
               'memory_target', 'processes', 'sessions', 'open_cursors', 'undo_retention',
               'db_block_size', 'compatible', 'optimizer_mode', 'cursor_sharing',
               'job_queue_processes', 'audit_trail', 'enable_pluggable_database')
ORDER BY name;
