-- title: 주요 설정값
SELECT name, setting, unit, source
FROM pg_settings
WHERE name IN ('max_connections', 'shared_buffers', 'effective_cache_size', 'work_mem',
               'maintenance_work_mem', 'wal_level', 'max_wal_size', 'checkpoint_timeout',
               'log_min_duration_statement', 'statement_timeout', 'idle_in_transaction_session_timeout',
               'autovacuum', 'default_transaction_isolation', 'timezone', 'server_encoding')
ORDER BY name;
