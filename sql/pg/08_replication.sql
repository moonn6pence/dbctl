-- title: 복제 상태 (Primary 에서는 Replica 목록, Replica 에서는 지연 시간)
SELECT pg_is_in_recovery() AS is_replica,
       CASE WHEN pg_is_in_recovery() THEN date_trunc('second', now() - pg_last_xact_replay_timestamp()) END AS replay_delay,
       r.client_addr, r.application_name, r.state, r.sync_state,
       r.write_lag, r.flush_lag, r.replay_lag
FROM (SELECT 1) dummy
LEFT JOIN pg_stat_replication r ON true;
