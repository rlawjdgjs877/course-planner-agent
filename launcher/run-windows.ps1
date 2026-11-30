# Plann 한 번에 실행 (Windows)
# "Plann 실행.bat" 을 더블클릭하면 이 스크립트가 돈다.
# 1) Python 3.10+ 와 Node.js 20+ 가 없으면 winget 으로 설치
# 2) 백엔드·프론트엔드 패키지 설치 (처음 한 번, 바뀌었을 때만 다시)
# 3) 백엔드(8000)와 프론트엔드(3000)를 각각 새 창에서 켜고 브라우저를 연다
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Backend = Join-Path $Root "backend"
$Frontend = Join-Path $Root "frontend"
$Marks = Join-Path $Root ".launcher"
New-Item -ItemType Directory -Force -Path $Marks | Out-Null

function Say($text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan }
function Fail($text) {
    Write-Host ""
    Write-Host "!! $text" -ForegroundColor Red
    Read-Host "엔터를 누르면 창이 닫힙니다"
    exit 1
}
function Refresh-Path {
    $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
}
function Winget-Install($id, $label) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Fail "$label 이(가) 없고 winget 도 없습니다. $label 을(를) 직접 설치한 뒤 다시 실행해 주세요."
    }
    Say "$label 설치 중 (처음 한 번, 몇 분 걸릴 수 있어요)"
    winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements
    Refresh-Path
}
function Find-Python {
    foreach ($cmd in @("py", "python", "python3")) {
        $found = Get-Command $cmd -ErrorAction SilentlyContinue
        if (-not $found) { continue }
        if ($found.Source -like "*WindowsApps*") { continue }  # 스토어로 보내는 가짜 python
        $extra = @()
        if ($cmd -eq "py") { $extra = @("-3") }
        try {
            $ok = & $cmd @extra -c "import sys; print(int(sys.version_info >= (3, 10)))" 2>$null
            if ($ok -eq "1") { return ,(@($cmd) + $extra) }
        } catch { }
    }
    return $null
}
function Node-Ok {
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) { return $false }
    try { return [int]((node -v).TrimStart("v").Split(".")[0]) -ge 20 } catch { return $false }
}
function Hash-File($path) { (Get-FileHash $path -Algorithm SHA256).Hash }
function Port-Busy($port) {
    try { return [bool](Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue) } catch { return $false }
}

Write-Host "Plann 실행기" -ForegroundColor Green
Write-Host "처음 실행할 때는 설치 때문에 5~10분 걸릴 수 있어요. 다음부터는 바로 켜집니다."

# 1. Python, Node
$py = Find-Python
if (-not $py) {
    Winget-Install "Python.Python.3.12" "Python"
    $py = Find-Python
    if (-not $py) { Fail "Python 을 설치했지만 찾지 못했습니다. 이 창을 닫고 Plann 실행.bat 을 한 번 더 눌러 주세요." }
}
if (-not (Node-Ok)) {
    Winget-Install "OpenJS.NodeJS.LTS" "Node.js"
    if (-not (Node-Ok)) { Fail "Node.js 를 설치했지만 찾지 못했습니다. 이 창을 닫고 Plann 실행.bat 을 한 번 더 눌러 주세요." }
}
$pyCmd = $py[0]
$pyArgs = @()
if ($py.Count -gt 1) { $pyArgs = $py[1..($py.Count - 1)] }

if ((Port-Busy 8000) -or (Port-Busy 3000)) {
    Fail "8000번이나 3000번 포트를 이미 다른 프로그램이 쓰고 있어요. Plann 이 이미 켜져 있다면 http://localhost:3000 으로 들어가면 됩니다. 아니면 그 프로그램을 끄고 다시 실행해 주세요."
}

# 2. 백엔드 준비
$venvPy = Join-Path $Backend ".venv\Scripts\python.exe"
if (-not (Test-Path $venvPy)) {
    Say "백엔드 가상환경 만드는 중"
    & $pyCmd @pyArgs -m venv (Join-Path $Backend ".venv")
    if ($LASTEXITCODE -ne 0) { Fail "가상환경을 만들지 못했습니다." }
}
$reqHash = (Hash-File (Join-Path $Backend "requirements.txt")) + (Hash-File (Join-Path $Backend "requirements-import.txt"))
$reqMark = Join-Path $Marks "backend.hash"
if (-not (Test-Path $reqMark) -or (Get-Content $reqMark -Raw).Trim() -ne $reqHash) {
    Say "백엔드 패키지 설치 중"
    & $venvPy -m pip install --upgrade pip -q
    & $venvPy -m pip install -q -r (Join-Path $Backend "requirements-import.txt")
    if ($LASTEXITCODE -ne 0) { Fail "백엔드 패키지를 설치하지 못했습니다. 인터넷 연결을 확인해 주세요." }
    # 학교 로그인 불러오기는 크롬을 쓴다. 크롬이 없으면 Playwright 의 크로미움을 받는다.
    $chrome = @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LocalAppData\Google\Chrome\Application\chrome.exe"
    ) | Where-Object { $_ -and (Test-Path $_) }
    if (-not $chrome) {
        Say "크롬이 없어 학교 로그인용 브라우저 받는 중"
        & $venvPy -m playwright install chromium
    }
    Set-Content -Path $reqMark -Value $reqHash
}
$envFile = Join-Path $Backend ".env"
if (-not (Test-Path $envFile)) { Copy-Item (Join-Path $Backend ".env.example") $envFile }

# 3. 프론트엔드 준비
$lockHash = Hash-File (Join-Path $Frontend "package-lock.json")
$lockMark = Join-Path $Marks "frontend.hash"
if (-not (Test-Path (Join-Path $Frontend "node_modules")) -or -not (Test-Path $lockMark) -or (Get-Content $lockMark -Raw).Trim() -ne $lockHash) {
    Say "프론트엔드 패키지 설치 중"
    Push-Location $Frontend
    npm ci --no-audit --no-fund
    $code = $LASTEXITCODE
    Pop-Location
    if ($code -ne 0) { Fail "프론트엔드 패키지를 설치하지 못했습니다. 인터넷 연결을 확인해 주세요." }
    Set-Content -Path $lockMark -Value $lockHash
}

# 4. 실행
Say "서버 켜는 중 (새 창 두 개가 열립니다. 끝낼 때는 그 두 창을 닫으면 돼요)"
Start-Process -FilePath $venvPy -ArgumentList @("-m", "uvicorn", "app.main:app", "--port", "8000") -WorkingDirectory $Backend
Start-Process -FilePath "cmd.exe" -ArgumentList @("/k", "title Plann frontend && npm run dev") -WorkingDirectory $Frontend

$url = "http://localhost:3000"
Write-Host "사이트가 뜰 때까지 기다리는 중..."
$ready = $false
for ($i = 0; $i -lt 120; $i++) {
    Start-Sleep -Seconds 2
    try {
        Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 5 | Out-Null
        $ready = $true
        break
    } catch { }
}
if (-not $ready) { Fail "4분이 지나도 사이트가 뜨지 않았습니다. 새로 열린 두 창에 나온 오류를 확인해 주세요." }
Start-Process $url
Write-Host ""
Write-Host "Plann 이 열렸어요: $url" -ForegroundColor Green
Write-Host "샘플 학생으로 바로 보려면: $url/?demo=1"
Write-Host "이 창은 닫아도 됩니다."
Start-Sleep -Seconds 8
