-- title: 주요 상태값 (가동시간, 연결, 캐시 적중률, 트랜잭션)
-- vertical: yes
SELECT current_setting('server_version') AS version,
       date_trunc('second', now() - pg_postmaster_start_time()) AS uptime,
       (SELECT count(*) FROM pg_stat_activity) AS connections,
       current_setting('max_connections') AS max_connections,
       (SELECT count(*) FROM pg_stat_activity WHERE state = 'active') AS active,
       (SELECT count(*) FROM pg_stat_activity WHERE state = 'idle in transaction') AS idle_in_transaction,
       round(100.0 * sum(blks_hit) / nullif(sum(blks_hit) + sum(blks_read), 0), 2) AS cache_hit_pct,
       sum(xact_commit) AS commits, sum(xact_rollback) AS rollbacks,
       sum(deadlocks) AS deadlocks, sum(temp_files) AS temp_files
FROM pg_stat_database;
