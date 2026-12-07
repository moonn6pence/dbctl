-- title: 주요 상태값 (가동시간, 연결, 쿼리 수)
SHOW GLOBAL STATUS WHERE Variable_name IN
 ('Uptime', 'Threads_connected', 'Threads_running', 'Max_used_connections', 'Connections',
  'Aborted_connects', 'Aborted_clients', 'Questions', 'Slow_queries', 'Com_select', 'Com_insert',
  'Com_update', 'Com_delete', 'Innodb_row_lock_waits', 'Innodb_row_lock_time_avg',
  'Innodb_buffer_pool_reads', 'Innodb_buffer_pool_read_requests', 'Created_tmp_disk_tables');
