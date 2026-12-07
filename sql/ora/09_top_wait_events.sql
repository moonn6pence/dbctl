-- title: 대기 이벤트 TOP 15 (인스턴스 기동 이후 누적, Idle 제외)
COLUMN event      FORMAT A45
COLUMN wait_class FORMAT A20
SELECT * FROM (
    SELECT event, wait_class, total_waits,
           ROUND(time_waited_micro / 1000000) AS time_waited_sec,
           ROUND(time_waited_micro / NULLIF(total_waits, 0) / 1000, 2) AS avg_ms
    FROM v$system_event
    WHERE wait_class <> 'Idle'
    ORDER BY time_waited_micro DESC
) WHERE ROWNUM <= 15;
