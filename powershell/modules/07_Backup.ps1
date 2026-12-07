# =============================================================================
#  modules/07_Backup.ps1 - 7) Backup : 덤프 백업
#  저장 경로: <BACKUP_DIR>\<폴더>\<커넥션>\<커넥션>__<DB>__<시각>[__schema].<확장자>
#    - MariaDB/MySQL : mariadb-dump/mysqldump → .sql.gz (DB 미지정 시 --all-databases)
#    - PostgreSQL    : pg_dump, custom(.dump) 또는 plain(.sql.gz). DB 마다 파일 1개
#    - Oracle        : ddl(DBMS_METADATA 로 스키마 DDL 을 로컬 .sql.gz) / expdp(서버 DIRECTORY 에 덤프, 로컬엔 로그) / both
#  덤프는 .part 로 쓰고 성공했을 때만 최종 이름으로 변경. gzip 은 .NET 내장 기능으로 압축
#  대상은 한 대씩 순차 실행
# =============================================================================

Register-Menu 7 'Backup (덤프 백업)' 'Mod-Backup'

$script:BkFails = 0
$script:BkOraMethod = ''      # 이번 실행에서 고른 Oracle 방식 (비우면 설정값)

function Get-MysqlDumpClient {
    param($c)
    if ($c.Engine -eq 'mariadb') { return Find-Exe @('mariadb-dump', 'mysqldump') }
    return Find-Exe @('mysqldump', 'mariadb-dump')
}

function Get-CompressExt {
    switch ($script:SET.BACKUP_COMPRESS) {
        'none' { return '' }
        'zstd' { if (Find-Exe @('zstd')) { return '.zst' } }
    }
    return '.gz'
}

# 원본(raw) → 최종 파일 (압축 설정 적용). 성공 시 최종 경로, 실패 시 $null
function Complete-BackupFile {
    param([string]$Raw, [string]$Final)
    $part = "$Final.part"
    try {
        switch -wildcard ($Final) {
            '*.gz'  { Compress-Gzip $Raw $part; Remove-Quiet @($Raw) }
            '*.zst' {
                $h = Invoke-Native @{ Key = 0; File = (Find-Exe @('zstd')); ArgList = @('-q', '-f', '--rm', '-o', $part, $Raw); TimeoutSec = 0 }
                if ($h.ExitCode -ne 0) { throw "zstd 실패: $($h.Err)" }
            }
            default { Move-Item -LiteralPath $Raw -Destination $part -Force }
        }
        Move-Item -LiteralPath $part -Destination $Final -Force
        return $Final
    } catch {
        Remove-Quiet @($Raw, $part)
        $script:BkMsg += "압축/저장 실패: $($_.Exception.Message) "
        return $null
    }
}

function Backup-Prune {
    param([string]$Dir)
    $days = [int]$script:SET.BACKUP_KEEP_DAYS
    if ($days -le 0) { return }
    $limit = (Get-Date).AddDays(-$days)
    $old = @(Get-ChildItem -LiteralPath $Dir -File -ErrorAction SilentlyContinue |
             Where-Object { ($_.Name -like '*.sql*' -or $_.Name -like '*.dump' -or $_.Name -like '*__expdp.log') -and $_.LastWriteTime -lt $limit })
    if ($old.Count) {
        $old | Remove-Item -Force -ErrorAction SilentlyContinue
        Write-C ("        보관기간({0}일) 지난 백업 {1}개 삭제" -f $days, $old.Count) 'DarkGray'
    }
}

# Oracle 스키마 DDL 추출 SQL
function Get-OraDdlSql {
    param([string]$Owner)
    return @"
BEGIN
    DBMS_METADATA.SET_TRANSFORM_PARAM(DBMS_METADATA.SESSION_TRANSFORM, 'SQLTERMINATOR', TRUE);
    DBMS_METADATA.SET_TRANSFORM_PARAM(DBMS_METADATA.SESSION_TRANSFORM, 'PRETTY', TRUE);
    DBMS_METADATA.SET_TRANSFORM_PARAM(DBMS_METADATA.SESSION_TRANSFORM, 'STORAGE', FALSE);
END;
/
SELECT ddl FROM (
    SELECT CASE o.object_type
               WHEN 'SEQUENCE' THEN 1 WHEN 'TYPE' THEN 2 WHEN 'TABLE' THEN 3 WHEN 'VIEW' THEN 5
               WHEN 'MATERIALIZED VIEW' THEN 6 WHEN 'FUNCTION' THEN 7 WHEN 'PROCEDURE' THEN 8
               WHEN 'PACKAGE' THEN 9 WHEN 'TRIGGER' THEN 10 ELSE 11 END AS ord,
           o.object_name,
           TO_CLOB(CHR(10) || '-- ' || o.object_type || ' ' || o.owner || '.' || o.object_name || CHR(10))
             || DBMS_METADATA.GET_DDL(REPLACE(o.object_type, ' ', '_'), o.object_name, o.owner) AS ddl
    FROM all_objects o
    WHERE o.owner = '$Owner'
      AND o.object_type IN ('SEQUENCE', 'TYPE', 'TABLE', 'VIEW', 'MATERIALIZED VIEW',
                            'FUNCTION', 'PROCEDURE', 'PACKAGE', 'TRIGGER', 'SYNONYM')
      AND o.generated = 'N' AND o.secondary = 'N'
      AND o.object_name NOT LIKE 'BIN`$%'
      AND NOT (o.object_type = 'TABLE' AND EXISTS
               (SELECT 1 FROM all_mviews m WHERE m.owner = o.owner AND m.mview_name = o.object_name))
    UNION ALL
    SELECT 4, i.index_name,
           TO_CLOB(CHR(10) || '-- INDEX ' || i.owner || '.' || i.index_name || CHR(10))
             || DBMS_METADATA.GET_DDL('INDEX', i.index_name, i.owner)
    FROM all_indexes i
    WHERE i.owner = '$Owner'
      AND i.index_type NOT IN ('LOB', 'IOT - TOP', 'CLUSTER')
      AND i.generated = 'N'
      AND NOT EXISTS (SELECT 1 FROM all_constraints c
                      WHERE c.owner = i.owner AND c.index_name = i.index_name)
)
ORDER BY ord, object_name;
"@
}

# 백업 1건 → $script:BkFiles, $script:BkNotes, $script:BkMsg / 반환: 'OK' | 'FAIL' | 'SKIP'
function Backup-One {
    param([int]$i, [bool]$SchemaOnly, [string]$DbsIn)
    $c = $script:Conns[$i]
    $script:BkFiles = @(); $script:BkNotes = @(); $script:BkMsg = ''
    if (-not $c.Pass) { $script:BkMsg = 'password 미입력'; return 'SKIP' }
    $ts = Stamp
    $name = Safe-Name $c.Name
    $suffix = if ($SchemaOnly) { '__schema' } else { '' }
    $root = Expand-UserPath $script:SET.BACKUP_DIR
    $dir = Join-Path (Join-Path $root (Safe-Name $c.Folder)) $name
    try { Ensure-Dir $dir } catch { $script:BkMsg = "디렉터리 생성 실패: $dir"; return 'FAIL' }
    $script:BkDir = $dir
    $cext = Get-CompressExt
    $extra = @(Get-ExtraOpts $c)
    $dbsText = if ($DbsIn) { $DbsIn } else { $c.Db }
    $dbs = @($dbsText -split '[\s,]+' | Where-Object { $_ })
    $err = New-TmpFile 'bkerr' '.txt'
    $ok = $true

    switch ($c.Fam) {
        'mysql' {
            $dump = Get-MysqlDumpClient $c
            if (-not $dump) { $script:BkMsg = 'mariadb-dump/mysqldump 를 찾을 수 없습니다'; return 'FAIL' }
            $opt = New-MysqlOptFile $c.Pass
            $a = @("--defaults-extra-file=$opt", '-h', $c.Host, '-P', $c.Port, '-u', $c.User)
            $a += @(Get-MysqlSslArgs $c $dump)
            $a += @($script:SET.BACKUP_MYSQL_OPTS -split '\s+' | Where-Object { $_ })
            if ($c.Engine -eq 'mariadb') {   # MySQL 8 mysqldump 로 MariaDB 덤프 시 column_statistics 오류 방지
                $hh = Invoke-Native @{ Key = 0; File = $dump; ArgList = @('--help'); TimeoutSec = 15 }
                if ($hh.Out -match '--column-statistics') { $a += '--column-statistics=0' }
            }
            if ($SchemaOnly) { $a += '--no-data' }
            $a += $extra
            $label = if ($dbs.Count) { ($dbs -join '+') } else { 'ALL' }
            $final = Join-Path $dir ('{0}__{1}__{2}{3}.sql{4}' -f $name, (Safe-Name $label), $ts, $suffix, $cext)
            $raw = "$final.raw"
            $a += "--result-file=$raw"
            if ($dbs.Count) { $a += '--databases'; $a += $dbs } else { $a += '--all-databases' }
            $h = Invoke-Native @{ Key = 0; File = $dump; ArgList = $a; ErrFile = $err; TimeoutSec = 0; Cleanup = @($opt) }
            if ($h.ExitCode -eq 0) {
                $f = Complete-BackupFile $raw $final
                if ($f) { $script:BkFiles += $f } else { $ok = $false }
            } else {
                Remove-Quiet @($raw); $ok = $false
                $m = First-Error $err; if (-not $m) { $m = "exit code $($h.ExitCode)" }
                $script:BkMsg += $m
            }
        }
        'pg' {
            $pgd = Find-Exe @('pg_dump')
            if (-not $pgd) { $script:BkMsg = 'pg_dump 를 찾을 수 없습니다'; return 'FAIL' }
            if (-not $dbs.Count) { $script:BkMsg = 'database 미지정 (conf 에 database 를 지정하거나 직접 입력)'; return 'SKIP' }
            foreach ($db in $dbs) {
                $a = @('-h', $c.Host, '-p', $c.Port, '-U', $c.User, '-w', '-d', $db)
                $a += @($script:SET.BACKUP_PG_OPTS -split '\s+' | Where-Object { $_ })
                $a += $extra
                if ($SchemaOnly) { $a += '--schema-only' }
                $env1 = @{ PGPASSWORD = $c.Pass; PGCONNECT_TIMEOUT = $script:SET.HC_TIMEOUT }
                if ($script:SET.BACKUP_PG_FORMAT -eq 'custom') {
                    $final = Join-Path $dir ('{0}__{1}__{2}{3}.dump' -f $name, (Safe-Name $db), $ts, $suffix)
                    $raw = "$final.part"
                    $h = Invoke-Native @{ Key = 0; File = $pgd; ArgList = ($a + @('-Fc', '-f', $raw)); Env = $env1; ErrFile = $err; TimeoutSec = 0 }
                    if ($h.ExitCode -eq 0) { Move-Item -LiteralPath $raw -Destination $final -Force; $script:BkFiles += $final }
                } else {
                    $final = Join-Path $dir ('{0}__{1}__{2}{3}.sql{4}' -f $name, (Safe-Name $db), $ts, $suffix, $cext)
                    $raw = "$final.raw"
                    $h = Invoke-Native @{ Key = 0; File = $pgd; ArgList = ($a + @('-f', $raw)); Env = $env1; ErrFile = $err; TimeoutSec = 0 }
                    if ($h.ExitCode -eq 0) { $f = Complete-BackupFile $raw $final; if ($f) { $script:BkFiles += $f } else { $ok = $false } }
                }
                if ($h.ExitCode -ne 0) {
                    Remove-Quiet @($raw); $ok = $false
                    $m = First-Error $err; if (-not $m) { $m = "exit code $($h.ExitCode)" }
                    $script:BkMsg += "[$db] $m "
                }
            }
        }
        'ora' {
            $schemaText = if ($DbsIn) { $DbsIn } elseif ($c.Schema) { $c.Schema } else { $c.User }
            $schemas = @($schemaText -split '[\s,]+' | Where-Object { $_ } | ForEach-Object { $_.ToUpper() })
            foreach ($s in $schemas) {
                if ($s -cnotmatch '^[A-Z][A-Z0-9_$#]*$') { $script:BkMsg = "스키마 이름이 올바르지 않습니다: $s"; return 'FAIL' }
            }
            $method = if ($script:BkOraMethod) { $script:BkOraMethod } else { $script:SET.BACKUP_ORA_METHOD }
            if ($method -eq 'ddl' -or $method -eq 'both') {
                foreach ($s in $schemas) {
                    $q = New-TmpFile 'ddl' '.sql'
                    Write-Utf8 $q ((Get-OraDdlSql $s) + "`n")
                    $final = Join-Path $dir ('{0}__{1}__{2}__ddl.sql{3}' -f $name, $s, $ts, $cext)
                    $raw = "$final.raw"
                    $rc = Invoke-DbBatch $i $q $raw $err 'raw' 0
                    Remove-Quiet @($q)
                    if ($rc -eq 0) {
                        if (-not (Read-Utf8 $raw).Trim()) { $script:BkNotes += "[$s] 추출된 객체가 없습니다 (스키마명/권한 확인)" }
                        $f = Complete-BackupFile $raw $final
                        if ($f) { $script:BkFiles += $f } else { $ok = $false }
                    } else {
                        Remove-Quiet @($raw); $ok = $false
                        $script:BkMsg += "[$s DDL] $(First-Error $err) "
                    }
                }
            }
            if ($method -eq 'expdp' -or $method -eq 'both') {
                if (-not (Backup-OraExpdp $c $SchemaOnly $dir $name $ts $schemas)) { $ok = $false }
            }
        }
    }
    Remove-Quiet @($err)
    $script:BkMsg = $script:BkMsg.Trim()
    if ($ok) { return 'OK' }
    if (-not $script:BkMsg) { $script:BkMsg = '실패' }
    return 'FAIL'
}

# Oracle Data Pump (비밀번호는 parfile 로만 전달)
function Backup-OraExpdp {
    param($c, [bool]$SchemaOnly, [string]$Dir, [string]$Name, [string]$Ts, [string[]]$Schemas)
    $expdp = Find-Exe @('expdp')
    if (-not $expdp) { $script:BkMsg += '[expdp] expdp 를 찾을 수 없습니다 (Instant Client Tools 패키지 필요) '; return $false }
    if ($c.Role) { $script:BkMsg += "[expdp] role($($c.Role)) 이 지정된 커넥션은 expdp 를 지원하지 않습니다 "; return $false }
    $base = Safe-Name ('{0}_{1}_{2}' -f $Name, ($Schemas -join '_'), $Ts)
    if ($SchemaOnly) { $base += '_meta' }
    $log = Join-Path $Dir "${base}__expdp.log"
    $par = New-TmpFile 'par' '.par'
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine(('USERID={0}/"{1}"@{2}' -f $c.User, $c.Pass, (Get-OraConnectString $c)))
    [void]$sb.AppendLine("DIRECTORY=$($script:SET.ORA_DP_DIR)")
    [void]$sb.AppendLine("DUMPFILE=$base.dmp")
    [void]$sb.AppendLine("LOGFILE=$base.log")
    [void]$sb.AppendLine("SCHEMAS=$($Schemas -join ',')")
    [void]$sb.AppendLine('FLASHBACK_TIME=SYSTIMESTAMP')
    if ($SchemaOnly) { [void]$sb.AppendLine('CONTENT=METADATA_ONLY') }
    foreach ($o in @($script:SET.EXPDP_OPTS -split '\s+' | Where-Object { $_ })) { [void]$sb.AppendLine($o) }
    Write-Utf8 $par $sb.ToString()
    $h = Invoke-Native @{ Key = 0; File = $expdp; ArgList = @("parfile=$par"); Env = (Get-OraEnv); OutFile = $log; ErrFile = "$log.err"; TimeoutSec = 0; Cleanup = @($par) }
    $e = Read-Utf8 "$log.err"
    if ($e.Trim()) { Append-Utf8 $log $e }
    Remove-Quiet @("$log.err")
    $script:BkFiles += $log
    switch ($h.ExitCode) {
        0 { $script:BkNotes += "서버 DIRECTORY $($script:SET.ORA_DP_DIR): $base.dmp, $base.log"; return $true }
        5 { $script:BkNotes += "서버 DIRECTORY $($script:SET.ORA_DP_DIR): $base.dmp (오류 포함)"
            $script:BkMsg += "[expdp] 완료됐지만 오류가 있습니다 (로그 확인: $log) "; return $false }
        default {
            $m = Read-Lines $log | Where-Object { $_ -match '^(ORA|UDE|UDI)-\d+' } | Select-Object -First 1
            if (-not $m) { $m = "exit code $($h.ExitCode) (로그: $log)" }
            $script:BkMsg += "[expdp] $m "; return $false
        }
    }
}

# 대상 순차 백업 + 결과 출력 → $script:BkFails
function Backup-Run {
    param([bool]$SchemaOnly, [string]$Dbs, [int[]]$Idx)
    $script:BkFails = 0; $k = 0
    foreach ($i in $Idx) {
        $k++
        $c = $script:Conns[$i]
        Write-Host ("  [{0}/{1}] " -f $k, $Idx.Count) -NoNewline
        Write-C "$($c.Folder)/$($c.Name)" 'White' -NoNewline
        Write-Host ' ... ' -NoNewline
        $t0 = Now-Sec
        $st = Backup-One $i $SchemaOnly $Dbs
        Write-Status $st $st
        if ($st -eq 'OK') {
            Write-Host (" ({0})" -f (Fmt-Duration ((Now-Sec) - $t0)))
            foreach ($f in $script:BkFiles) {
                $size = (Get-Item -LiteralPath $f -ErrorAction SilentlyContinue).Length
                Write-Host "        $f  " -NoNewline; Write-C (Human-Size $size) 'DarkGray'
            }
            foreach ($n in $script:BkNotes) { Write-C "        * $n" 'Cyan' }
            Backup-Prune $script:BkDir
        } else {
            Write-Host "  $($script:BkMsg)"
            foreach ($f in $script:BkFiles) { Write-Host "        (생성) $f" }
            foreach ($n in $script:BkNotes) { Write-C "        * $n" 'Cyan' }
            $script:BkFails++
        }
    }
    Write-Host ''
    Write-Host "  합계 $($Idx.Count)  |  " -NoNewline; Write-Status 'OK' "성공 $($Idx.Count - $script:BkFails)"
    Write-Host '  |  ' -NoNewline; Write-Status 'FAIL' "실패/생략 $($script:BkFails)"; Write-Host ''
}

function Mod-Backup {
    if (-not (Load-ConfOrWarn 'Backup')) { return }
    while (Select-Targets 'Backup') { Backup-Flow $script:TargetIdx }
}

function Backup-Flow {
    param([int[]]$Idx)
    $S = $script:SET
    Print-Header "Backup > $($script:TargetLabel)"
    Show-Targets $Idx
    Write-Host ''
    $comp = $S.BACKUP_COMPRESS
    if ($comp -eq 'zstd' -and (Get-CompressExt) -ne '.zst') { $comp = 'zstd (미설치 → gzip 사용)' }
    $keep = if ([int]$S.BACKUP_KEEP_DAYS -gt 0) { "$($S.BACKUP_KEEP_DAYS)일" } else { '무제한' }
    Write-Host ("  저장 위치   : {0}" -f (Join-Path (Expand-UserPath $S.BACKUP_DIR) '<폴더>\<커넥션>'))
    Write-Host ("  압축        : {0}   PG 형식: {1}   보관기간: {2}" -f $comp, $S.BACKUP_PG_FORMAT, $keep)
    Write-Host ("  MySQL 옵션  : {0}" -f $S.BACKUP_MYSQL_OPTS)
    if ($S.BACKUP_PG_OPTS) { Write-Host ("  PG 옵션     : {0}" -f $S.BACKUP_PG_OPTS) }
    Write-C '  (99) Settings 에서 변경)' 'DarkGray'
    Write-Host ''

    $dbs = ''
    if ($Idx.Count -eq 1) {
        $c = $script:Conns[$Idx[0]]
        if ($c.Fam -eq 'ora') {
            $hint = if ($c.Schema) { $c.Schema } else { $c.User.ToUpper() }
            $dbs = Ask "백업할 스키마 (공백으로 여러 개, 엔터: $hint): "
        } else {
            $hint = if ($c.Db) { "conf 값: $($c.Db)" } elseif ($c.Fam -eq 'mysql') { 'conf 미지정 → 전체 DB' } else { 'conf 미지정 → 반드시 입력' }
            $dbs = Ask "백업할 DB (공백으로 여러 개, 엔터: $hint): "
        }
    }

    $script:BkOraMethod = ''
    if (@($Idx | Where-Object { $script:Conns[$_].Fam -eq 'ora' }).Count) {
        Write-C "  Oracle 백업 방식 (기본: $($S.BACKUP_ORA_METHOD))" 'White'
        Menu-Item 1 'DDL 추출   - 스키마 정의를 로컬 .sql 로 저장 (데이터 제외)'
        Menu-Item 2 "expdp      - 서버 DIRECTORY($($S.ORA_DP_DIR))에 덤프 생성, 로컬엔 로그만"
        Menu-Item 3 '둘 다'
        switch (Ask '선택 (엔터: 기본값): ') { '1' { $script:BkOraMethod = 'ddl' } '2' { $script:BkOraMethod = 'expdp' } '3' { $script:BkOraMethod = 'both' } }
        Write-Host ''
    }

    Menu-Item 1 '스키마 + 데이터 [기본]'
    Menu-Item 2 '스키마만 (테이블/뷰/프로시저 정의, Oracle expdp 는 METADATA_ONLY)'
    $schemaOnly = ((Ask '백업 종류 (엔터: 1): ') -eq '2')

    if (Show-ProdBanner $Idx) { Write-Host '    백업은 조회 작업이지만 대용량 DB 는 I/O 부하가 생길 수 있습니다.'; Write-Host '' }
    if (-not (Confirm-YN "$($Idx.Count)개 대상 백업을 시작할까요?")) { Msg-Info '취소했습니다.'; Pause-Key; return }
    Write-Host ''
    Ensure-Passwords $Idx
    Write-Host ''
    Backup-Run $schemaOnly $dbs $Idx
    Write-Host ''
    Pause-Key
}
