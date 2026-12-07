-- title: 리소스 한도 사용량 (세션/프로세스 등)
COLUMN resource_name FORMAT A25
COLUMN initial_allocation FORMAT A12
COLUMN limit_value FORMAT A12
SELECT resource_name, current_utilization, max_utilization, initial_allocation, limit_value
FROM v$resource_limit
WHERE resource_name IN ('processes', 'sessions', 'transactions', 'enqueue_locks', 'parallel_max_servers')
ORDER BY resource_name;
