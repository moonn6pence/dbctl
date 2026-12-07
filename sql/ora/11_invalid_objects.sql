-- title: INVALID 객체 (스키마 / 유형별)
COLUMN owner       FORMAT A25
COLUMN object_type FORMAT A25
SELECT owner, object_type, COUNT(*) AS cnt
FROM dba_objects
WHERE status = 'INVALID'
GROUP BY owner, object_type
ORDER BY owner, object_type;
