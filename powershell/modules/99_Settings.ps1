# =============================================================================
#  modules/99_Settings.ps1 - 99) Settings
# =============================================================================

Register-Menu 99 'Settings' 'Mod-Settings'

# 선택지 고르기: Options = @('값:설명', ...)
function Settings-Choose {
    param([string]$Key, [string]$Desc, [string[]]$Options)
    Write-Host ''
    Write-C "  $Desc" 'White' -NoNewline; Write-Host "  (현재: $($script:SET[$Key]))"
    for ($k = 0; $k -lt $Options.Count; $k++) {
        $p = $Options[$k].Split(':', 2)
        Menu-Item ($k + 1) ("{0}  - {1}" -f $p[0], $p[1])
    }
    $r = Ask '번호 입력 (취소는 엔터): '
    if (-not $r) { return }
    $n = 0
    if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $Options.Count) {
        $v = $Options[$n - 1].Split(':', 2)[0]
        if (Set-Setting $Key $v) { Msg-Ok "$Key = $v" }
    } else { Msg-Err "잘못된 입력입니다: $r" }
    Pause-Key
}

function Settings-AskInt {
    param([string]$Key, [string]$Desc, [int]$Min, [int]$Max)
    $r = Ask ("{0} [{1}-{2}] (현재 {3}, 취소는 엔터): " -f $Desc, $Min, $Max, $script:SET[$Key])
    if (-not $r) { return }
    if (Test-IntRange $r $Min $Max) { if (Set-Setting $Key $r) { Msg-Ok "$Key = $r" } }
    else { Msg-Err "$Min~$Max 사이 숫자를 입력하세요." }
}

function Settings-AskText {
    param([string]$Key, [string]$Desc)
    Write-Host ''
    Write-C "  $Desc" 'White'
    $cur = if ($script:SET[$Key]) { $script:SET[$Key] } else { '(없음)' }
    Write-Host "  현재: $cur"
    $r = Ask '새 값 (취소: 엔터, 비우기: -): '
    if (-not $r) { return }
    if ($r -eq '-') { $r = '' }
    if (Set-Setting $Key $r) { Msg-Ok ("{0} = {1}" -f $Key, $(if ($r) { $r } else { '(없음)' })) }
    Pause-Key
}

function Mod-Settings {
    while ($true) {
        [void](Load-Conf)
        $S = $script:SET
        Print-Header 'Settings'
        Write-Host '  conf 파일   : ' -NoNewline; Write-C $script:CONF_FILE 'White'
        if (Test-Path -LiteralPath $script:CONF_FILE) { Write-Host "  등록 현황   : 커넥션 $($script:Conns.Count)개 / 폴더 $($script:Folders.Count)개" }
        else { Write-Host '  등록 현황   : ' -NoNewline; Write-C '파일 없음' 'Red' }
        Write-Host "  설정 파일   : $($script:RcFile)"
        Write-Host ''
        $sqlTo = if ([int]$S.SQL_TIMEOUT -gt 0) { "$($S.SQL_TIMEOUT)초" } else { '제한 없음' }
        $keep = if ([int]$S.BACKUP_KEEP_DAYS -gt 0) { "$($S.BACKUP_KEEP_DAYS)일" } else { '자동 삭제 안 함' }
        $pgo = if ($S.BACKUP_PG_OPTS) { $S.BACKUP_PG_OPTS } else { '(없음)' }
        $exo = if ($S.EXPDP_OPTS) { $S.EXPDP_OPTS } else { '(없음)' }
        Write-C '  [ conf 파일 ]' 'DarkGray'
        Menu-Item 1  'conf 파일 경로 변경'
        Menu-Item 2  'conf 파일 검사 (경고/오류 확인)'
        Menu-Item 3  '등록된 커넥션 전체 보기'
        Menu-Item 4  'conf 파일 편집'
        Menu-Item 5  '샘플 conf 파일 생성'
        Write-C '  [ 동작 설정 ]' 'DarkGray'
        Menu-Item 6  "fzf 사용                   : $($S.USE_FZF)"
        Menu-Item 7  "운영 DB 접속 확인 방식     : $($S.PROD_CONFIRM)"
        Menu-Item 8  "운영 폴더 자동 인식 패턴   : $($S.PROD_PATTERN)"
        Menu-Item 9  "클라이언트 프롬프트 표시   : $($S.SET_PROMPT)"
        Menu-Item 10 "동시 실행 수 / 접속 타임아웃 : $($S.HC_PARALLEL)개 / $($S.HC_TIMEOUT)초"
        Menu-Item 11 "최근 접속 표시 개수        : $($S.RECENT_SIZE)"
        Write-C '  [ SQL Run / Backup ]' 'DarkGray'
        Menu-Item 12 "SQL Run 제한 시간          : $sqlTo"
        Menu-Item 13 "백업 저장 위치             : $($S.BACKUP_DIR)"
        Menu-Item 14 "백업 압축                  : $($S.BACKUP_COMPRESS)"
        Menu-Item 15 "PostgreSQL 백업 형식       : $($S.BACKUP_PG_FORMAT)"
        Menu-Item 16 "MySQL 덤프 옵션            : $($S.BACKUP_MYSQL_OPTS)"
        Menu-Item 17 "pg_dump 추가 옵션          : $pgo"
        Menu-Item 18 "백업 보관 기간             : $keep"
        Write-C '  [ Oracle 백업 ]' 'DarkGray'
        Menu-Item 19 "Oracle 백업 기본 방식      : $($S.BACKUP_ORA_METHOD)"
        Menu-Item 20 "expdp DIRECTORY            : $($S.ORA_DP_DIR)"
        Menu-Item 21 "expdp 추가 옵션            : $exo"
        $sslca = if ($S.SSL_CA) { $S.SSL_CA } else { '(없음)' }
        Write-C '  [ MySQL/MariaDB TLS ]' 'DarkGray'
        Menu-Item 22 "SSL CA 파일                : $sslca"
        Menu-Item 23 "서버 인증서 검증           : $($S.SSL_VERIFY)"
        Write-C '  [ 기타 ]' 'DarkGray'
        Menu-Item 24 '필요 프로그램 설치 확인'
        Menu-Item 25 '최근 접속 기록 삭제'
        Write-C '  [ SQL 파일 ]' 'DarkGray'
        $sqld = if ($S.SQL_DIR) { $S.SQL_DIR } else { '(실행한 현재 폴더)' }
        Menu-Item 26 "SQL 파일 폴더 (fzf 검색 위치): $sqld"
        Write-C '  [ 쿼리 패널 (DB Connect 화면 분할, Windows Terminal) ]' 'DarkGray'
        $wtTag = if ($script:IsWin -and (Find-Exe @('wt'))) { '' } else { '  (wt.exe 없음)' }
        Menu-Item 27 "쿼리 패널                  : $($S.QUERY_PANEL)$wtTag"
        Menu-Item 28 "쿼리 보내기 방식           : $($S.QUERY_SEND)"
        Menu-Item 29 "쿼리 패널 폭               : $($S.QUERY_PANEL_WIDTH)%"
        Menu-Item 30 '쿼리 폴더 열기 (공용 / 개인 경로 보기)'
        Write-Host ''
        Menu-Item 0  '뒤로'
        Write-Host ''
        $r = Ask '메뉴 번호 입력: '
        switch ($r) {
            '1'  { Settings-ConfPath }
            '2'  { [void](Load-Conf); Show-ConfPermWarning
                   if ($script:ConfWarnings.Count) { Show-ConfWarnings } else { Msg-Ok "문제 없음 (커넥션 $($script:Conns.Count)개)" }
                   Pause-Key }
            '3'  { [void](Load-Conf); if ($script:Conns.Count) { Show-AllConns } else { Msg-Warn '등록된 커넥션이 없습니다.' }; Pause-Key }
            '4'  { Settings-EditConf }
            '5'  { Settings-SampleConf }
            '6'  { Settings-Choose 'USE_FZF' 'fzf 사용 (검색/대상 선택/CLI 검색)' @('auto:설치되어 있으면 사용', 'on:항상 사용 (미설치 시 일반 검색)', 'off:사용 안 함') }
            '7'  { Settings-Choose 'PROD_CONFIRM' '운영(PROD) DB 접속 시 확인 방식' @("yes:'yes' 입력 시 접속", 'name:커넥션 이름을 정확히 입력해야 접속', 'off:경고만 표시') }
            '8'  { Settings-ProdPattern }
            '9'  { Settings-Choose 'SET_PROMPT' '클라이언트 프롬프트에 (커넥션명), [PROD] 표시' @('on:표시', 'off:클라이언트 기본 프롬프트 사용') }
            '10' { Settings-AskInt 'HC_PARALLEL' '동시 실행 수 (Health Check, 조회용 SQL Run)' 1 64
                   Settings-AskInt 'HC_TIMEOUT' '접속 타임아웃(초)' 1 120; Pause-Key }
            '11' { Settings-AskInt 'RECENT_SIZE' '최근 접속 표시 개수' 1 100; Pause-Key }
            '12' { Settings-AskInt 'SQL_TIMEOUT' 'SQL Run 제한 시간(초, 0 = 제한 없음)' 0 86400; Pause-Key }
            '13' { Settings-AskText 'BACKUP_DIR' '백업 저장 위치' }
            '14' { Settings-Choose 'BACKUP_COMPRESS' '백업 압축 (MySQL 덤프, PG plain, Oracle DDL)' @('gzip:gzip (.gz, 내장 기능)', 'zstd:zstd (.zst, zstd.exe 필요 - 없으면 gzip)', 'none:압축 안 함') }
            '15' { Settings-Choose 'BACKUP_PG_FORMAT' 'PostgreSQL 백업 형식' @('custom:pg_restore 용 .dump (압축, 선택 복원 가능)', 'plain:SQL 텍스트 (.sql + 압축)') }
            '16' { Settings-AskText 'BACKUP_MYSQL_OPTS' 'mariadb-dump/mysqldump 옵션' }
            '17' { Settings-AskText 'BACKUP_PG_OPTS' 'pg_dump 추가 옵션 (예: --no-owner --no-privileges)' }
            '18' { Settings-AskInt 'BACKUP_KEEP_DAYS' '백업 보관 기간(일, 0 = 자동 삭제 안 함)' 0 3650; Pause-Key }
            '19' { Settings-Choose 'BACKUP_ORA_METHOD' 'Oracle 백업 기본 방식 (CLI -B 와 메뉴 기본값)' @('ddl:스키마 DDL 을 로컬 .sql 로 추출 (데이터 제외)', 'expdp:Data Pump - 서버 DIRECTORY 에 덤프 생성, 로컬엔 로그', 'both:둘 다') }
            '20' { Settings-AskText 'ORA_DP_DIR' 'expdp DIRECTORY 객체 이름 (RDS 는 DATA_PUMP_DIR)' }
            '21' { Settings-AskText 'EXPDP_OPTS' 'expdp 추가 옵션 (공백 구분, 예: COMPRESSION=ALL PARALLEL=2 EXCLUDE=STATISTICS)' }
            '22' { Settings-SslCa }
            '23' { Settings-Choose 'SSL_VERIFY' 'MySQL/MariaDB 서버 인증서 검증 (conf 의 ssl_verify 가 우선)' @('on:검증 (SSL CA 파일 필요할 수 있음)', 'off:검증 안 함 - 서버 위장을 막지 못하고, 암호화되지 않은 연결도 허용될 수 있음') }
            '24' { Settings-CheckTools }
            '25' { if (Confirm-YN '최근 접속 기록을 삭제할까요?') { Clear-DbHistory; Msg-Ok '삭제했습니다.' }; Pause-Key }
            '26' { Settings-AskText 'SQL_DIR' 'SQL Run 에서 SQL 파일을 고를 때 검색할 폴더 (하위 폴더 포함, 비우면 실행한 현재 폴더)' }
            '27' { Settings-Choose 'QUERY_PANEL' 'DB Connect 때 오른쪽에 자주 쓰는 쿼리 패널 (Windows Terminal 안에서만)' @('auto:Windows Terminal 이고 창 폭이 120칸 이상이면 사용', 'on:항상 사용 (안 되면 경고 후 패널 없이)', 'off:사용 안 함') }
            '28' { Settings-Choose 'QUERY_SEND' '쿼리 패널에서 Enter 를 눌렀을 때' @('insert:왼쪽 창에 붙여넣기만 (실행은 직접 Enter)', 'execute:붙여넣고 바로 실행 (운영 DB 는 붙여넣기만)', 'copy:클립보드에 복사만') }
            '29' { Settings-AskInt 'QUERY_PANEL_WIDTH' '쿼리 패널 폭(%)' 25 70; Pause-Key }
            '30' { Settings-QueryDirs }
            '0'  { return }
            'b'  { return }
            'q'  { throw 'DBCTL_EXIT' }
            ''   { }
            default { Msg-Err "잘못된 입력입니다: $r"; Pause-Key }
        }
    }
}

function Settings-QueryDirs {
    $pers = Join-Path $script:AppDir 'queries'
    Write-Host ''
    Write-Host "  공용 (git 으로 배포)       : $(Join-Path $script:QueryDir '<mysql|pg|ora>')"
    Write-Host "  개인 (같은 이름이면 우선)  : $(Join-Path $pers '<mysql|pg|ora>')"
    Write-C '  파일 형식: -- title: 제목 / -- param: 이름 설명 / 본문에 {{이름:str}} {{이름:list}} {{이름:num}} {{이름=기본값}}' 'DarkGray'
    if ($script:IsWin -and (Confirm-YN '개인 쿼리 폴더를 탐색기로 열까요?')) {
        try { Ensure-Dir $pers; Start-Process explorer.exe -ArgumentList ('"' + $pers + '"') } catch { Msg-Err $_.Exception.Message }
    }
    Pause-Key
}

function Settings-ConfPath {
    $r = Ask '새 conf 파일 경로 (취소는 엔터): '
    if ($r) {
        $p = Expand-UserPath $r
        if (-not (Test-Path -LiteralPath $p)) { Msg-Warn '해당 파일이 아직 없습니다. 5) 샘플 생성으로 만들 수 있습니다.' }
        if (Set-Setting 'CONF_FILE' $p) {
            $script:CONF_FILE = $p
            Msg-Ok "저장됨: $p"
            if ($script:OptConf -or $env:DBCTL_CONF -or $env:DBCONN_CONF) { Msg-Warn '-Conf 옵션/DBCTL_CONF 환경변수가 있으면 다음 실행 때는 그 값이 우선합니다.' }
        }
    }
    Pause-Key
}

function Settings-EditConf {
    $ed = if ($env:VISUAL) { $env:VISUAL } elseif ($env:EDITOR) { $env:EDITOR } else { $null }
    if (-not $ed) { $ed = if ($script:IsWin) { 'notepad.exe' } else { Find-Exe @('vim', 'vi', 'nano') } }
    if (-not $ed) { Msg-Err '사용할 에디터가 없습니다. EDITOR 환경변수를 설정하세요.'; Pause-Key; return }
    if ($script:IsWin) { Start-Process -FilePath $ed -ArgumentList ('"' + $script:CONF_FILE + '"') -Wait }
    else { & $ed $script:CONF_FILE }
}

function Settings-SampleConf {
    $sample = $script:SampleConf
    if (-not (Test-Path -LiteralPath $sample)) { Msg-Err "샘플 파일이 없습니다: $sample"; Pause-Key; return }
    if ((Test-Path -LiteralPath $script:CONF_FILE) -and -not (Confirm-YN "$($script:CONF_FILE) 파일이 이미 있습니다. 덮어쓸까요?")) {
        Msg-Info '취소했습니다.'; Pause-Key; return
    }
    try {
        Ensure-Dir (Split-Path -Parent $script:CONF_FILE)
        Copy-Item -LiteralPath $sample -Destination $script:CONF_FILE -Force
        Protect-File $script:CONF_FILE
        Msg-Ok "샘플 생성 완료: $($script:CONF_FILE)"
    } catch { Msg-Err "샘플 생성 실패: $($_.Exception.Message)" }
    Pause-Key
}

# SSL CA 파일 지정 (RDS CA 번들 다운로드 지원)
function Settings-SslCa {
    $rdsUrl = 'https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem'
    $rdsPath = Join-Path $script:AppDir 'rds-global-bundle.pem'
    Write-Host ''
    Write-C '  MySQL/MariaDB TLS CA 파일 (conf 의 ssl_ca 가 우선)' 'White'
    Write-Host '  MariaDB 클라이언트 11.4+ 는 서버 인증서를 검증하므로, RDS 등 사설 CA 를 쓰는 DB 는 CA 파일이 필요합니다.'
    Write-Host ''
    Menu-Item 1 "Amazon RDS CA 번들 다운로드 후 지정 ($rdsPath)"
    Menu-Item 2 '파일 경로 직접 입력'
    Menu-Item 3 '지정 해제'
    $r = Ask '번호 입력 (취소는 엔터): '
    switch ($r) {
        '1' {
            try {
                Ensure-Dir $script:AppDir
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                Invoke-WebRequest -Uri $rdsUrl -OutFile $rdsPath -UseBasicParsing
                if (Set-Setting 'SSL_CA' $rdsPath) { Msg-Ok "다운로드 및 지정 완료: $rdsPath" }
            } catch {
                Msg-Err "다운로드 실패: $($_.Exception.Message)"
                Write-Host "  브라우저로 $rdsUrl 을 받아 2) 로 경로를 지정하세요."
            }
        }
        '2' {
            $p = Ask 'CA 파일 경로: '
            if ($p) {
                $full = Expand-UserPath $p
                if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { Msg-Warn "파일이 없습니다: $full (그래도 저장합니다)" }
                if (Set-Setting 'SSL_CA' $full) { Msg-Ok "SSL_CA = $full" }
            }
        }
        '3' { if (Set-Setting 'SSL_CA' '') { Msg-Ok 'SSL CA 지정을 해제했습니다.' } }
        default { return }
    }
    Pause-Key
}

function Settings-ProdPattern {
    Write-Host ''
    Write-Host '  conf 에 env 를 지정하지 않은 커넥션은 폴더명이 이 정규식과 맞으면 운영(PROD)으로 취급합니다.'
    Write-Host '  (대소문자 무시, - 입력 시 비활성화)'
    $r = Ask "새 패턴 (현재: $($script:SET.PROD_PATTERN), 취소는 엔터): "
    if (-not $r) { return }
    if ($r -eq '-') { $r = '' }
    if ($r) { try { [void]('test' -match $r) } catch { Msg-Err "올바르지 않은 정규식입니다: $r"; Pause-Key; return } }
    if (Set-Setting 'PROD_PATTERN' $r) { Msg-Ok ("PROD_PATTERN = {0}" -f $(if ($r) { $r } else { '(비활성화)' })) }
    Pause-Key
}

function Settings-CheckTools {
    $tools = @('mariadb', 'mysql', 'psql', 'sqlplus', 'sql', 'mariadb-dump', 'mysqldump', 'pg_dump', 'expdp', 'zstd', 'fzf', 'less')
    foreach ($t in $tools) {
        $p = Find-Exe @($t)
        if ($p) {
            $v = ''
            # sqlplus/sql 은 -V, expdp 는 버전 옵션이 없어 생략 (--version 을 주면 로그인 대기에 걸림)
            if ($t -ne 'expdp') {
                $arg = if ($t -eq 'sqlplus' -or $t -eq 'sql') { '-V' } else { '--version' }
                $h = Invoke-Native @{ Key = 0; File = $p; ArgList = @($arg); TimeoutSec = 15 }
                $v = (($h.Out -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First 1)
            }
            Write-C (Pad $t 13) 'Green' -NoNewline; Write-Host "$p  " -NoNewline; Write-C ([string]$v).Trim() 'DarkGray'
        } else {
            Write-C (Pad $t 13) 'Red' -NoNewline; Write-Host '설치되지 않음'
        }
    }
    Write-Host ''
    Write-C '  * mariadb 또는 mysql, psql, sqlplus 또는 sql(SQLcl) 은 사용하는 엔진만 있으면 됩니다.' 'DarkGray'
    Write-C '  * 백업: mariadb-dump 또는 mysqldump, pg_dump, expdp(Instant Client Tools). gzip 압축은 내장 기능' 'DarkGray'
    Write-C '  * fzf(검색 편의), less(결과 보기), zstd(압축) 는 선택 사항' 'DarkGray'
    Pause-Key
}
