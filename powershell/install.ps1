# =============================================================================
#  install.ps1 - dbctl 설치 (현재 사용자 기준, 관리자 권한 불필요)
#    1) 다운로드 차단 표시 해제 (Unblock-File)
#    2) 실행 정책 확인 (필요 시 CurrentUser 를 RemoteSigned 로)
#    3) 이 폴더를 사용자 PATH 에 추가 → 어디서나 dbctl 실행
#    4) conf 파일이 없으면 샘플 복사 (%APPDATA%\dbctl\db.conf)
#
#  실행:  powershell -ExecutionPolicy Bypass -File .\install.ps1
# =============================================================================

$ErrorActionPreference = 'Stop'
$dir = $PSScriptRoot
Write-Host "dbctl 설치 위치: $dir"
Write-Host ''

# 1) 인터넷에서 받은 파일의 차단 표시 해제
if (Get-Command Unblock-File -ErrorAction SilentlyContinue) {
    Get-ChildItem -LiteralPath $dir -Recurse -File | Unblock-File
    Write-Host '[OK]    파일 차단 해제'
}

# 2) 실행 정책
$pol = Get-ExecutionPolicy
if ($pol -eq 'Restricted' -or $pol -eq 'AllSigned' -or $pol -eq 'Undefined') {
    Write-Host "[INFO]  현재 실행 정책: $pol  (이 상태로는 .ps1 스크립트를 실행할 수 없습니다)"
    $a = Read-Host '현재 사용자의 실행 정책을 RemoteSigned 로 바꿀까요? (y/N)'
    if ($a -match '^(y|yes)$') {
        try {
            Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
            Write-Host '[OK]    실행 정책: RemoteSigned (CurrentUser)'
        } catch {
            Write-Host "[WARN]  실행 정책을 바꾸지 못했습니다 (그룹 정책으로 막혀 있을 수 있음): $($_.Exception.Message)"
            Write-Host '        → dbctl.cmd 로 실행하면 실행 정책과 관계없이 동작합니다.'
        }
    } else {
        Write-Host '[INFO]  변경하지 않았습니다. dbctl.cmd 로 실행하면 실행 정책과 관계없이 동작합니다.'
    }
} else {
    Write-Host "[OK]    실행 정책: $pol"
}

# 3) 사용자 PATH 에 추가
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if (-not $userPath) { $userPath = '' }
$parts = @($userPath -split ';' | Where-Object { $_ })
if ($parts -notcontains $dir) {
    [Environment]::SetEnvironmentVariable('Path', (($parts + $dir) -join ';'), 'User')
    $env:Path = "$env:Path;$dir"
    Write-Host '[OK]    사용자 PATH 에 추가 (새로 여는 터미널부터 적용)'
} else {
    Write-Host '[OK]    이미 PATH 에 있습니다'
}

# 4) conf 파일
$appDir = Join-Path $env:APPDATA 'dbctl'
$conf = Join-Path $appDir 'db.conf'
if (-not (Test-Path -LiteralPath $conf)) {
    if (-not (Test-Path -LiteralPath $appDir)) { [void](New-Item -ItemType Directory -Path $appDir -Force) }
    $sample = Join-Path $dir 'db.conf.sample'
    if (-not (Test-Path -LiteralPath $sample)) { $sample = Join-Path (Split-Path -Parent $dir) 'db.conf.sample' }
    Copy-Item -LiteralPath $sample -Destination $conf
    Write-Host "[OK]    샘플 conf 생성: $conf"
} else {
    Write-Host "[OK]    conf 파일 있음: $conf"
}

Write-Host ''
Write-Host '설치 완료. 새 PowerShell(또는 cmd) 창을 열고 다음을 실행하세요:'
Write-Host '    dbctl            # 메뉴'
Write-Host '    dbctl -Help      # 도움말'
Write-Host ''
Write-Host "conf 편집: notepad `"$conf`"   (UTF-8 로 저장)"
