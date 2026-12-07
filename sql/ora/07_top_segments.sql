-- title: 큰 세그먼트 TOP 20 (시스템 스키마 제외)
COLUMN owner        FORMAT A20
COLUMN segment_name FORMAT A40
COLUMN segment_type FORMAT A18
COLUMN tablespace_name FORMAT A20
SELECT * FROM (
    SELECT owner, segment_name, segment_type, tablespace_name, ROUND(bytes / 1024 / 1024, 1) AS size_mb
    FROM dba_segments
    WHERE owner NOT IN ('SYS', 'SYSTEM', 'SYSAUX', 'XDB', 'MDSYS', 'CTXSYS', 'ORDSYS', 'WMSYS',
                        'OUTLN', 'DBSNMP', 'AUDSYS', 'GSMADMIN_INTERNAL', 'LBACSYS', 'OJVMSYS',
                        'APPQOSSYS', 'DVSYS', 'RDSADMIN')
    ORDER BY bytes DESC
) WHERE ROWNUM <= 20;
