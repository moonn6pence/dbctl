-- title: 주요 설정값
SHOW GLOBAL VARIABLES WHERE Variable_name IN
 ('version', 'read_only', 'max_connections', 'innodb_buffer_pool_size', 'long_query_time',
  'slow_query_log', 'wait_timeout', 'interactive_timeout', 'max_allowed_packet',
  'transaction_isolation', 'tx_isolation', 'character_set_server', 'collation_server',
  'time_zone', 'binlog_format', 'log_bin', 'gtid_mode', 'sql_mode');
