# =============================================================================
#  modules/04_HealthCheck.ps1 - 4) Health Check
#  TCP 포트 연결 → 로그인 + 버전 조회를 동시에 검사해 표로 출력
#  대상이 하나면 서버 상세 정보도 표시
# =============================================================================

Register-Menu 4 'Health Check (연결 상태 점검)' 'Mod-HealthCheck'

$script:HcRes = @{}     # [인덱스] = @{Tcp; Login; Ms; Msg}
$script:HcFails = 0

function Mod-HealthCheck {
    if (-not (Load-ConfOrWarn 'Health Check')) { return }
    while (Select-Targets 'Health Check') {
        Hc-Interactive $script:TargetIdx
    }
}

function Hc-Interactive {
    param([int[]]$Idx)
    Print-Header "Health Check > $($script:TargetLabel)"
    Write-Host ("  타임아웃 {0}초, 동시 {1}개 (99) Settings 에서 변경)" -f $script:SET.HC_TIMEOUT, $script:SET.HC_PARALLEL)
    Write-Host ''
    if ($Idx.Count -eq 1 -and -not $script:Conns[$Idx[0]].Pass) {
        Msg-Info 'conf 에 비밀번호가 없습니다. 입력하면 로그인까지 검사합니다.'
        [void](Ensure-Password $Idx[0])
        Write-Host ''
    }
    Hc-Run $Idx
    Hc-Print $Idx
    if ($Idx.Count -eq 1) { Hc-Detail $Idx[0] }
    Write-Host ''
    if (Confirm-YN '결과를 CSV 파일로 저장할까요?') {
        $f = Join-Path (Join-Path $script:StateDir 'healthcheck') ("hc_{0}.csv" -f (Stamp))
        if (Hc-SaveCsv $f $Idx) { Msg-Ok "저장됨: $f" } else { Msg-Err "저장 실패: $f" }
    }
    Pause-Key
}

function Get-VersionSql {
    param($c)
    switch ($c.Fam) {
        'mysql' { return 'SELECT VERSION();' }
        'pg'    { return 'SHOW server_version;' }
        'ora'   { return "SELECT product || ' ' || version FROM product_component_version WHERE product LIKE 'Oracle%' AND ROWNUM = 1;" }
    }
}

# 1단계 TCP (동시) → 2단계 로그인 (동시) → $script:HcRes
function Hc-Run {
    param([int[]]$Idx)
    $to = [int]$script:SET.HC_TIMEOUT
    $script:HcRes = @{}
    $tcpTargets = @()
    foreach ($i in $Idx) {
        $c = $script:Conns[$i]
        if ($c.Host) { $tcpTargets += @{ Key = $i; Host = $c.Host; Port = $c.Port } }
    }
    $tcp = @{}
    if ($tcpTargets.Count) { $tcp = Test-TcpMany $tcpTargets $to }

    $specs = @()
    foreach ($i in $Idx) {
        $c = $script:Conns[$i]
        $t = '-'; $ms = 0
        if ($c.Host) {
            $r = $tcp[$i]; $ms = $r.Ms
            if (-not $r.Ok) {
                $script:HcRes[$i] = @{ Tcp = 'FAIL'; Login = '-'; Ms = $ms; Msg = "TCP 연결 실패 ($($c.Host):$($c.Port))" }
                continue
            }
            $t = 'OK'
        }
        if (-not $c.Pass) {
            $script:HcRes[$i] = @{ Tcp = $t; Login = 'SKIP'; Ms = $ms; Msg = 'password 미설정 → 로그인 검사 생략' }
            continue
        }
        $f = New-TmpFile 'hc' '.sql'
        Write-Utf8 $f ((Get-VersionSql $c) + "`n")
        $spec = New-BatchSpec $i $f "$f.out" "$f.err" 'raw' ($to + 5) $to
        if (-not $spec) {
            $script:HcRes[$i] = @{ Tcp = $t; Login = 'FAIL'; Ms = 0; Msg = (First-Error "$f.err") }
            continue
        }
        $spec.Cleanup += @($f)
        $spec.Tcp = $t
        $specs += $spec
    }
    if ($specs.Count) {
        $res = Invoke-NativeParallel $specs ([int]$script:SET.HC_PARALLEL) -Progress:($specs.Count -gt 1)
        foreach ($spec in $specs) {
            $i = $spec.Key; $h = $res[$i]
            $out = Read-Utf8 $spec.OutFile
            if ($h.ExitCode -eq 0) {
                $ver = ($out -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
                $script:HcRes[$i] = @{ Tcp = $spec.Tcp; Login = 'OK'; Ms = $h.Ms; Msg = ([string]$ver).Trim() }
            } else {
                $m = if ($h.ExitCode -eq 124) { "로그인 timeout (${to}s)" } else { First-Error $spec.ErrFile }
                if (-not $m) { $m = "exit code $($h.ExitCode)" }
                $script:HcRes[$i] = @{ Tcp = $spec.Tcp; Login = 'FAIL'; Ms = $h.Ms; Msg = $m }
            }
            Remove-Quiet @($spec.OutFile, $spec.ErrFile)
        }
    }
    foreach ($i in $Idx) { if (-not $script:HcRes.ContainsKey($i)) { $script:HcRes[$i] = @{ Tcp = 'FAIL'; Login = '-'; Ms = 0; Msg = '검사 결과 없음' } } }
}

# 결과 표 → $script:HcFails
function Hc-Print {
    param([int[]]$Idx)
    $wf = 6; $wn = 4; $we = 6
    foreach ($i in $Idx) {
        $c = $script:Conns[$i]
        if ($c.Folder.Length -gt $wf) { $wf = $c.Folder.Length }
        if ($c.Name.Length -gt $wn) { $wn = $c.Name.Length }
        if ($c.Engine.Length -gt $we) { $we = $c.Engine.Length }
    }
    Write-C ('  {0}  {1}  {2}  {3}  {4}  {5}  {6}  {7}' -f (PadL 'No' 3), (Pad 'FOLDER' $wf), (Pad 'NAME' $wn), (Pad 'ENGINE' $we), (Pad 'TCP' 4), (Pad 'LOGIN' 5), (PadL 'TIME' 8), 'VERSION / MESSAGE') 'White'
    $n = 0; $ok = 0; $fail = 0; $skip = 0
    foreach ($i in $Idx) {
        $n++
        $c = $script:Conns[$i]; $r = $script:HcRes[$i]
        if ($r.Tcp -eq 'FAIL' -or $r.Login -eq 'FAIL') { $fail++ } elseif ($r.Login -eq 'SKIP') { $skip++ } else { $ok++ }
        Write-Host ('  {0}  {1}  {2}  {3}  ' -f (PadL $n 3), (Pad $c.Folder $wf), (Pad $c.Name $wn), (Pad $c.Engine $we)) -NoNewline
        Write-Status $r.Tcp (Pad $r.Tcp 4); Write-Host '  ' -NoNewline
        Write-Status $r.Login (Pad $r.Login 5)
        Write-Host ('  {0}  {1}' -f (PadL "$($r.Ms)ms" 8), (Truncate $r.Msg 70))
    }
    Write-Host ''
    Write-Host "  합계 $n  |  " -NoNewline; Write-Status 'OK' "정상 $ok"; Write-Host '  |  ' -NoNewline
    Write-Status 'FAIL' "실패 $fail"; Write-Host '  |  ' -NoNewline; Write-Status 'SKIP' "생략 $skip"; Write-Host ''
    if (@($Idx | Where-Object { $script:HcRes[$_].Msg -match 'certificate|TLS/SSL' }).Count) {
        Write-Host ''
        Msg-Warn 'TLS 인증서 오류가 있습니다 → 99) Settings → 22) SSL CA 파일 지정 (RDS CA 번들 다운로드 가능) 또는 23) 인증서 검증 끄기'
    }
    $script:HcFails = $fail
}

# 단일 커넥션 상세 정보 (로그인 성공 시)
function Hc-Detail {
    param([int]$i)
    if ($script:HcRes[$i].Login -ne 'OK') { return }
    $c = $script:Conns[$i]
    Write-Host ''
    Write-C "  [ 상세 정보 ]  $($c.Folder)/$($c.Name)" 'White'
    $queries = @()
    switch ($c.Fam) {
        'mysql' {
            $queries += ,@('vertical', @"
SELECT @@hostname AS hostname, @@version AS version, @@version_comment AS version_comment,
       @@read_only AS read_only, @@max_connections AS max_connections,
       @@character_set_server AS charset, @@time_zone AS time_zone, NOW() AS server_time;
"@, '')
            $queries += ,@('table', @"
SHOW GLOBAL STATUS WHERE Variable_name IN
 ('Uptime','Threads_connected','Threads_running','Max_used_connections','Questions','Slow_queries','Aborted_connects');
"@, '')
        }
        'pg' {
            $queries += ,@('vertical', @"
SELECT inet_server_addr() AS server_addr,
       current_setting('server_version') AS version,
       pg_is_in_recovery() AS in_recovery,
       date_trunc('second', now() - pg_postmaster_start_time()) AS uptime,
       (SELECT count(*) FROM pg_stat_activity) AS connections,
       (SELECT count(*) FROM pg_stat_activity WHERE state = 'active') AS active,
       current_setting('max_connections') AS max_connections,
       current_database() AS current_db,
       pg_size_pretty(pg_database_size(current_database())) AS current_db_size,
       now() AS server_time;
"@, '')
        }
        'ora' {
            $queries += ,@('table', @"
COLUMN name FORMAT A16
COLUMN value FORMAT A70
SELECT 'db_name' AS name, SYS_CONTEXT('USERENV','DB_NAME') AS value FROM dual
UNION ALL SELECT 'instance_name', SYS_CONTEXT('USERENV','INSTANCE_NAME') FROM dual
UNION ALL SELECT 'service_name', SYS_CONTEXT('USERENV','SERVICE_NAME') FROM dual
UNION ALL SELECT 'container', SYS_CONTEXT('USERENV','CON_NAME') FROM dual
UNION ALL SELECT 'server_host', SYS_CONTEXT('USERENV','SERVER_HOST') FROM dual
UNION ALL SELECT 'session_user', SYS_CONTEXT('USERENV','SESSION_USER') FROM dual
UNION ALL SELECT 'server_time', TO_CHAR(SYSTIMESTAMP, 'YYYY-MM-DD HH24:MI:SS TZH:TZM') FROM dual;
"@, '')
            $queries += ,@('table', @"
COLUMN name FORMAT A16
COLUMN value FORMAT A70
SELECT 'version' AS name, version AS value FROM v`$instance
UNION ALL SELECT 'status', status FROM v`$instance
UNION ALL SELECT 'startup_time', TO_CHAR(startup_time, 'YYYY-MM-DD HH24:MI:SS') FROM v`$instance
UNION ALL SELECT 'uptime_days', TO_CHAR(ROUND(SYSDATE - startup_time, 1)) FROM v`$instance
UNION ALL SELECT 'database_role', database_role FROM v`$database
UNION ALL SELECT 'open_mode', open_mode FROM v`$database
UNION ALL SELECT 'log_mode', log_mode FROM v`$database
UNION ALL SELECT 'sessions', TO_CHAR(COUNT(*)) FROM v`$session
UNION ALL SELECT 'sessions_limit', value FROM v`$parameter WHERE name = 'sessions';
"@, 'v$instance/v$database 조회 권한이 없어 일부 정보를 생략합니다. (SELECT_CATALOG_ROLE 필요)')
        }
    }
    foreach ($q in $queries) {
        $f = New-TmpFile 'detail' '.sql'
        Write-Utf8 $f ($q[1] + "`n")
        $rc = Invoke-DbBatch $i $f "$f.out" "$f.err" $q[0] 30
        if ($rc -eq 0) {
            foreach ($l in (Read-Lines "$f.out")) {
                if ($l -match '^\*+ \d+\. row \*+$' -or $l -match '^-\[ RECORD') { continue }
                Write-Host "    $l"
            }
        } elseif ($q[2]) { Msg-Warn $q[2] }
        else { Msg-Warn "상세 정보 일부 조회 실패: $(First-Error "$f.err")" }
        Remove-Quiet @($f, "$f.out", "$f.err")
    }
}

function Hc-SaveCsv {
    param([string]$Path, [int[]]$Idx)
    try {
        Ensure-Dir (Split-Path -Parent $Path)
        $sb = New-Object Text.StringBuilder
        [void]$sb.AppendLine((Csv-Row @('folder', 'name', 'engine', 'host', 'port', 'env', 'prod', 'tcp', 'login', 'time_ms', 'result')))
        foreach ($i in $Idx) {
            $c = $script:Conns[$i]; $r = $script:HcRes[$i]
            [void]$sb.AppendLine((Csv-Row @($c.Folder, $c.Name, $c.Engine, $c.Host, $c.Port, $c.Env, [int]$c.Prod, $r.Tcp, $r.Login, $r.Ms, $r.Msg)))
        }
        # Excel 에서 한글이 깨지지 않도록 BOM 포함
        [IO.File]::WriteAllText($Path, $sb.ToString(), (New-Object Text.UTF8Encoding($true)))
        return $true
    } catch { return $false }
}
