-- title: 유지보수 · autovacuum 임계치를 넘은 테이블 (dead tuple·XID age)
-- param: limit 표시 개수
-- autovacuum 이 곧 처리해야 할 테이블. 계속 남아 있으면 autovacuum 이 밀리는 중
-- xid_age 가 freeze_max_age 에 가까우면 wraparound 방지용 강제 vacuum 이 돌게 됨
WITH s AS (
    SELECT current_setting('autovacuum_vacuum_threshold')::float    AS vt,
           current_setting('autovacuum_vacuum_scale_factor')::float AS vsf,
           current_setting('autovacuum_freeze_max_age')::float      AS fma
),
o AS (
    SELECT pg_class.oid AS relid, split_part(opt, '=', 1) AS param, split_part(opt, '=', 2) AS value
    FROM pg_class, unnest(reloptions) AS opt
)
SELECT format('%I.%I', n.nspname, c.relname)          AS relation,
       pg_size_pretty(pg_table_size(c.oid))           AS table_size,
       age(c.relfrozenxid)                            AS xid_age,
       coalesce(ofma.value::float, s.fma)             AS freeze_max_age,
       round((coalesce(ovt.value::float, s.vt) + coalesce(ovsf.value::float, s.vsf) * c.reltuples)::numeric) AS vacuum_trigger_tuples,
       st.n_dead_tup                                  AS dead_tuples,
       st.last_autovacuum,
       st.last_vacuum
FROM pg_class c
JOIN pg_namespace n          ON n.oid = c.relnamespace
JOIN pg_stat_all_tables st   ON st.relid = c.oid
CROSS JOIN s
LEFT JOIN o ovt  ON ovt.relid  = c.oid AND ovt.param  = 'autovacuum_vacuum_threshold'
LEFT JOIN o ovsf ON ovsf.relid = c.oid AND ovsf.param = 'autovacuum_vacuum_scale_factor'
LEFT JOIN o ofma ON ofma.relid = c.oid AND ofma.param = 'autovacuum_freeze_max_age'
WHERE c.relkind = 'r'
  AND n.nspname <> 'pg_catalog'
  AND (age(c.relfrozenxid) >= coalesce(ofma.value::float, s.fma)
       OR coalesce(ovt.value::float, s.vt) + coalesce(ovsf.value::float, s.vsf) * c.reltuples <= st.n_dead_tup)
ORDER BY age(c.relfrozenxid) DESC
LIMIT {{limit:num=50}};
