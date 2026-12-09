<#
.SYNOPSIS
    dbctl 업데이트 / Update dbctl from a zip, tar.gz or folder (for networks without git access)

.DESCRIPTION
    git 을 쓸 수 없는 환경(폐쇄망 등)에서, 반입한 zip / tar.gz / 압축을 푼 폴더로 설치 폴더를 교체합니다.
    git clone 으로 설치했다면 `git pull` 을 쓰세요.

    1) 새 버전 확인 (powershell\dbctl.ps1 이 있는지, 현재/새 버전 표시)
    2) 기존 폴더를 <dbctl>.bak.<시각> 으로 이름 변경 → 새 버전 배치
    3) 직접 추가한 sql\ 프리셋, queries\ 공용 쿼리, modules\ 파일 중 새 버전에 없는 것을 복원
    4) 차단 표시 해제, bash 스크립트 줄바꿈을 LF 로 보정 (WSL 에서 같은 폴더를 쓰는 경우 대비)
    5) install.ps1 실행 (PATH 등록, 이미 돼 있으면 건너뜀)
    6) 오래된 백업 정리
    conf, 설정, 이력은 설치 폴더 밖(%APPDATA%\dbctl, %LOCALAPPDATA%\dbctl)에 있어 그대로 유지됩니다.

.PARAMETER Source
    새 버전 zip / tar.gz 파일 또는 압축을 푼 폴더

.PARAMETER Dest
    설치 폴더 (기본: 이 스크립트가 들어 있는 dbctl 폴더)

.PARAMETER Keep
    남길 백업 개수 (기본 3, 0 = 모두 보관)

.PARAMETER Yes
    확인 없이 진행

.PARAMETER Rollback
    직전 백업으로 되돌리기

.PARAMETER NoInstall
    install.ps1 을 실행하지 않음

.EXAMPLE
    update.ps1 C:\transfer\dbctl-20261209.zip
.EXAMPLE
    update.ps1 -Rollback
#>
param(
    [Parameter(Position = 0)][string]$Source,
    [string]$Dest,
    [int]$Keep = 3,
    [switch]$Yes,
    [switch]$Rollback,
    [switch]$NoInstall
)

$ErrorActionPreference = 'Stop'

function Info { param([string]$m) Write-Host '[INFO]  ' -ForegroundColor Cyan -NoNewline; Write-Host $m }
function Ok   { param([string]$m) Write-Host '[OK]    ' -ForegroundColor Green -NoNewline; Write-Host $m }
function Warn { param([string]$m) Write-Host '[WARN]  ' -ForegroundColor Yellow -NoNewline; Write-Host $m }
function Fail { param([string]$m) Write-Host '[ERROR] ' -ForegroundColor Red -NoNewline; Write-Host $m; exit 1 }

function Confirm-Step {
    param([string]$Prompt)
    if ($Yes) { return $true }
    $a = Read-Host "$Prompt (y/N)"
    return ($a -match '^(y|yes)$')
}

function Get-DbctlVersion {
    param([string]$Dir)
    $v = @()
    $sh = Join-Path (Join-Path $Dir 'bash') 'dbctl.sh'
    $ps = Join-Path (Join-Path $Dir 'powershell') 'dbctl.ps1'
    if (Test-Path -LiteralPath $sh) {
        $m = Select-String -LiteralPath $sh -Pattern '^VERSION="([^"]+)"' | Select-Object -First 1
        if ($m) { $v += 'bash ' + $m.Matches[0].Groups[1].Value }
    }
    if (Test-Path -LiteralPath $ps) {
        $m = Select-String -LiteralPath $ps -Pattern "\`$script:VERSION = '([^']+)'" | Select-Object -First 1
        if ($m) { $v += 'PowerShell ' + $m.Matches[0].Groups[1].Value }
    }
    if ($v.Count) { return ($v -join ' / ') }
    return ''
}

# 이름이 겹치지 않는 경로 (같은 초에 다시 실행해도 안전)
function Get-FreePath {
    param([string]$Base)
    $p = $Base; $i = 1
    while (Test-Path -LiteralPath $p) { $p = "${Base}_$i"; $i++ }
    return $p
}

# ---- 경로 ---------------------------------------------------------------------
if (-not $Dest) { $Dest = Split-Path -Parent $PSScriptRoot }      # powershell\ 의 상위 = dbctl 설치 폴더
$Dest = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Dest).TrimEnd('\', '/')
$parent = Split-Path -Parent $Dest
$name = Split-Path -Leaf $Dest
$origLocation = (Get-Location).ProviderPath

# 설치 폴더 안에 있으면 폴더 이름을 바꿀 수 없으므로 상위 폴더로 이동
function Leave-Dest {
    if (-not (Test-Path -LiteralPath $parent)) { [void](New-Item -ItemType Directory -Path $parent -Force) }
    Set-Location -LiteralPath $parent
    [Environment]::CurrentDirectory = $parent
}
function Restore-Location {
    if ($origLocation -and (Test-Path -LiteralPath $origLocation)) { Set-Location -LiteralPath $origLocation }
}

# ---- 되돌리기 ----------------------------------------------------------------
if ($Rollback) {
    $bak = Get-ChildItem -LiteralPath $parent -Directory -Filter "$name.bak.*" -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    if (-not $bak) { Fail "백업이 없습니다: $(Join-Path $parent "$name.bak.*")" }
    Info "현재: $Dest ($(Get-DbctlVersion $Dest))"
    Info "백업: $($bak.FullName) ($(Get-DbctlVersion $bak.FullName))"
    if (-not (Confirm-Step '백업으로 되돌릴까요?')) { Info '취소했습니다.'; exit 0 }
    Leave-Dest
    $failed = ''
    try {
        if (Test-Path -LiteralPath $Dest) {
            $failed = Get-FreePath ("$Dest.failed." + (Get-Date -Format yyyyMMdd_HHmmss))
            Rename-Item -LiteralPath $Dest -NewName (Split-Path -Leaf $failed)
        }
        Rename-Item -LiteralPath $bak.FullName -NewName $name
    } catch {
        Fail "되돌리기 실패: $($_.Exception.Message)  (다른 창이나 탐색기에서 폴더를 쓰고 있는지 확인하세요)"
    }
    Restore-Location
    Ok "되돌렸습니다: $(Get-DbctlVersion $Dest)  (교체 전 폴더: $failed)"
    exit 0
}

# ---- 확인 --------------------------------------------------------------------
if (-not $Source) { Fail '새 버전 zip / tar.gz / 폴더를 지정하세요. 예: update.ps1 C:\transfer\dbctl-20261209.zip' }
$Source = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Source)
if (-not (Test-Path -LiteralPath $Source)) { Fail "파일이 없습니다: $Source" }
if (Test-Path -LiteralPath (Join-Path $Dest '.git')) { Fail "$Dest 는 git clone 입니다. 'git -C $Dest pull' 로 업데이트하세요." }

if (-not (Test-Path -LiteralPath $parent)) { [void](New-Item -ItemType Directory -Path $parent -Force) }
$work = Join-Path $parent ('_dbctl_update_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
[void](New-Item -ItemType Directory -Path $work -Force)

try {
    # ---- 새 버전 풀기 --------------------------------------------------------
    $src = Join-Path $work 'src'
    if (Test-Path -LiteralPath $Source -PathType Container) {
        Copy-Item -LiteralPath $Source -Destination $src -Recurse
    } else {
        if (Get-Command Unblock-File -ErrorAction SilentlyContinue) { Unblock-File -LiteralPath $Source }
        [void](New-Item -ItemType Directory -Path $src -Force)
        if ($Source -match '\.zip$') {
            try { Expand-Archive -LiteralPath $Source -DestinationPath $src -Force }
            catch { Fail "압축 해제 실패: $Source ($($_.Exception.Message))" }
        } elseif ($Source -match '\.(tar\.gz|tgz)$') {
            $tar = Get-Command tar -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $tar) { Fail 'tar.gz 를 풀 tar 명령이 없습니다. zip 을 쓰세요.' }
            & $tar.Path -xzf $Source -C $src
            if ($LASTEXITCODE -ne 0) { Fail "압축 해제 실패: $Source" }
        } else {
            Fail "지원하지 않는 형식입니다 (zip, tar.gz, 폴더): $Source"
        }
    }

    # 압축 안 최상위 폴더 이름(dbctl, dbctl-main 등)에 상관없이 powershell\dbctl.ps1 이 있는 폴더를 찾음
    $marker = Join-Path 'powershell' 'dbctl.ps1'
    $new = $null
    if (Test-Path -LiteralPath (Join-Path $src $marker)) { $new = $src }
    else {
        foreach ($d in (Get-ChildItem -LiteralPath $src -Directory)) {
            if (Test-Path -LiteralPath (Join-Path $d.FullName $marker)) { $new = $d.FullName; break }
        }
    }
    if (-not $new) { Fail "dbctl 이 아닌 것 같습니다 (powershell\dbctl.ps1 없음): $Source" }

    $oldVer = Get-DbctlVersion $Dest
    $newVer = Get-DbctlVersion $new
    Write-Host ''
    Write-Host '  설치 폴더 : ' -NoNewline; Write-Host $Dest -ForegroundColor White
    Write-Host ('  현재 버전 : ' + $(if ($oldVer) { $oldVer } else { '(설치 안 됨)' }))
    Write-Host '  새 버전   : ' -NoNewline; Write-Host $newVer -ForegroundColor White
    Write-Host ''
    if ($oldVer -and $oldVer -eq $newVer) { Warn '같은 버전입니다.' }
    if (-not (Confirm-Step '업데이트할까요?')) { Info '취소했습니다.'; exit 0 }

    # ---- 교체 ----------------------------------------------------------------
    Leave-Dest
    $bak = ''
    if (Test-Path -LiteralPath $Dest) {
        $bak = Get-FreePath ("$Dest.bak." + (Get-Date -Format yyyyMMdd_HHmmss))
        try { Rename-Item -LiteralPath $Dest -NewName (Split-Path -Leaf $bak) }
        catch { Fail "기존 폴더 백업(이름 변경) 실패: $($_.Exception.Message)  (다른 창이나 탐색기에서 폴더를 쓰고 있는지 확인하세요)" }
    }
    try { Move-Item -LiteralPath $new -Destination $Dest }
    catch {
        if ($bak) { Rename-Item -LiteralPath $bak -NewName $name }
        Fail "새 버전 배치 실패. 기존 폴더를 되돌렸습니다. ($($_.Exception.Message))"
    }

    # 인터넷에서 받은 파일 표시 해제
    if (Get-Command Unblock-File -ErrorAction SilentlyContinue) {
        Get-ChildItem -LiteralPath $Dest -Recurse -File | Unblock-File
    }

    # bash 스크립트 줄바꿈을 LF 로 (WSL 에서 이 폴더를 /mnt/c/... 로 같이 쓰는 경우 대비)
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $Dest 'bash') -Recurse -File -Filter '*.sh' -ErrorAction SilentlyContinue)) {
        $bytes = [IO.File]::ReadAllBytes($f.FullName)
        if ([Array]::IndexOf($bytes, [byte]13) -ge 0) {
            $text = [Text.Encoding]::UTF8.GetString($bytes).Replace("`r`n", "`n")
            [IO.File]::WriteAllText($f.FullName, $text, (New-Object Text.UTF8Encoding($false)))
        }
    }

    # 직접 추가한 파일 복원: 백업에만 있고 새 버전에 없는 파일
    if ($bak) {
        $restored = 0
        foreach ($sub in @('sql', 'queries', (Join-Path 'bash' 'modules'), (Join-Path 'powershell' 'modules'))) {
            $from = Join-Path $bak $sub
            if (-not (Test-Path -LiteralPath $from)) { continue }
            foreach ($f in @(Get-ChildItem -LiteralPath $from -Recurse -File)) {
                $rel = $f.FullName.Substring($bak.Length).TrimStart('\', '/')
                $target = Join-Path $Dest $rel
                if (-not (Test-Path -LiteralPath $target)) {
                    $dir = Split-Path -Parent $target
                    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
                    Copy-Item -LiteralPath $f.FullName -Destination $target
                    Info "복원: $rel"
                    $restored++
                }
            }
        }
        if ($restored) { Ok "직접 추가한 파일 ${restored}개를 새 버전으로 옮겼습니다." }
    }

    # PATH 등록 등 (이미 돼 있으면 건너뜀)
    if (-not $NoInstall) {
        Write-Host ''
        & (Join-Path (Join-Path $Dest 'powershell') 'install.ps1')
    }

    # 오래된 백업 정리
    if ($Keep -gt 0) {
        $old = @(Get-ChildItem -LiteralPath $parent -Directory -Filter "$name.bak.*" | Sort-Object Name)
        if ($old.Count -gt $Keep) {
            foreach ($o in $old[0..($old.Count - $Keep - 1)]) {
                Remove-Item -LiteralPath $o.FullName -Recurse -Force
                Info "오래된 백업 삭제: $($o.Name)"
            }
        }
    }

    Restore-Location
    Write-Host ''
    Ok ("업데이트 완료: {0} → {1}" -f $(if ($oldVer) { $oldVer } else { '(새로 설치)' }), $newVer)
    if ($bak) { Info "문제가 있으면 되돌리기: $(Join-Path (Join-Path $Dest 'powershell') 'update.ps1') -Rollback" }
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}
