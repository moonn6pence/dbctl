-- title: 크기 · 스키마 안의 큰 세그먼트
-- param: owner 스키마(소유자)
-- param: limit 표시 개수
SELECT * FROM (
    SELECT segment_name, segment_type, tablespace_name, ROUND(bytes / 1024 / 1024, 1) AS size_mb
    FROM dba_segments
    WHERE owner = UPPER({{owner:str}})
    ORDER BY bytes DESC
) WHERE ROWNUM <= {{limit:num=20}};
