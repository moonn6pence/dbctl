-- title: 열린 트랜잭션 (오래된 순, idle in transaction 포함)
SELECT pid, usename, datname, state,
       date_trunc('second', now() - xact_start) AS xact_age,
       date_trunc('second', now() - state_change) AS state_age,
       left(regexp_replace(query, '\s+', ' ', 'g'), 100) AS last_query
FROM pg_stat_activity
WHERE xact_start IS NOT NULL AND pid <> pg_backend_pid()
ORDER BY xact_start;
