# ============================================================================
#  Ciewer 发行版验收脚本（Windows）
#
#  在干净环境（建议：临时目录 + 中文/空格路径）里解压发行版、启动、跑真实
#  预览链路，然后清理。用于验证「内置 JRE + 内置 LibreOffice」确实生效。
#
#  用法：
#    pwsh -File tools/smoke-release.ps1                       # 用 dist 下最新的 zip
#    pwsh -File tools/smoke-release.ps1 -PackageZip <zip路径>
#    pwsh -File tools/smoke-release.ps1 -KeepWork            # 保留解压目录便于排查
#
#  前置：本机有 python（用于起一个临时文件服务器给 Ciewer 抓取样例文件）
# ============================================================================
[CmdletBinding()]
param(
    [string]$PackageZip,
    [int]$ServerPort = 8099,
    [int]$FixturePort = 18080,
    # 验收时使用独立端口，避免和机器上已运行的 LibreOffice / 实例互相干扰
    [string]$OfficePorts = '2011,2012',
    [switch]$KeepWork
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

if (-not $PackageZip) {
    $PackageZip = Get-ChildItem (Join-Path $Root 'dist') -Filter 'Ciewer-*-windows-x64.zip' -ErrorAction SilentlyContinue |
                  Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $PackageZip -or -not (Test-Path $PackageZip)) { throw '没有找到发行版 zip，请先运行 tools/build-release.ps1' }

$python = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $python) { throw '需要 python 来启动样例文件服务器' }

$results = [System.Collections.Generic.List[object]]::new()
function Check($name, $ok, $detail = '') {
    $results.Add([pscustomobject]@{ Item = $name; Result = $(if ($ok) { 'PASS' } else { 'FAIL' }); Detail = $detail })
    $color = if ($ok) { 'Green' } else { 'Red' }
    Write-Host ("  [{0}] {1} {2}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $name, $detail) -ForegroundColor $color
}

# 工作目录刻意带中文和空格，顺便验证路径健壮性
$Work = Join-Path $env:TEMP ('发行版 验收 ' + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$FixtureDir = Join-Path $Work '样例'
New-Item -ItemType Directory -Force -Path $FixtureDir | Out-Null

# 端口必须"真的能 bind"：只看有没有 LISTENING 不够 ——
#   ① Windows 上别的进程把它当**出站端口**用时（netstat 里是 CLOSE_WAIT/ESTABLISHED），监听绑定会 WSAEACCES；
#   ② Hyper-V/WSL 会占用动态端口段（netsh int ipv4 show excludedportrange）。
# 这两种情况 Get-NetTCPConnection -State Listen 都看不出来，必须实际试绑一次。
function Test-PortBindable([int]$p) {
    $listener = $null
    try {
        $listener = [System.Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $p)
        $listener.Start()
        return $true
    } catch {
        return $false
    } finally {
        if ($listener) { try { $listener.Stop() } catch { } }
    }
}
function Get-FreePort([int]$start) {
    for ($p = $start; $p -lt $start + 30; $p++) {
        if (Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue) { continue }
        if (-not (Test-PortBindable $p)) { continue }
        return $p
    }
    throw "从 $start 起找不到可绑定的端口"
}
$requestedServerPort = $ServerPort
$ServerPort  = Get-FreePort $ServerPort
$FixturePort = Get-FreePort $FixturePort
if ($ServerPort -ne $requestedServerPort) {
    Write-Host "  [WARN] 端口 $requestedServerPort 被占用，改用 $ServerPort" -ForegroundColor Yellow
}
$base = "http://127.0.0.1:$ServerPort"

$pythonProc = $null
$javaProc   = $null

try {
    # --- 1. 解压 -----------------------------------------------------------
    Write-Host "`n== 1. 解压到：$Work" -ForegroundColor Cyan
    $zipBase = [System.IO.Path]::GetFileNameWithoutExtension($PackageZip)
    & tar -xf $PackageZip -C $Work
    if ($LASTEXITCODE -ne 0) { throw "解压失败：$PackageZip" }
    $PkgHome = Join-Path $Work $zipBase
    Check '解压出包根目录' (Test-Path (Join-Path $PkgHome 'bin\startup.bat')) $PkgHome
    Check '内置 JRE 存在' (Test-Path (Join-Path $PkgHome 'jre\bin\java.exe'))
    Check '内置 LibreOffice 存在' (Test-Path (Join-Path $PkgHome 'libreoffice\program\soffice.exe'))

    # --- 2. 准备样例 ------------------------------------------------------
    Write-Host "`n== 2. 准备样例文件" -ForegroundColor Cyan
    $samples = Join-Path $Root 'test-files'
    Copy-Item (Join-Path $samples '*') $FixtureDir -Recurse -Force
    # 追加一个 GBK 编码的文本，验证 jdk.charsets 是否内置成功
    $gbkText = ("中文编码测试：GBK 文本内容应正常显示，不能出现乱码。" * 8)
    [System.IO.File]::WriteAllBytes((Join-Path $FixtureDir 'GBK编码.txt'),
        [System.Text.Encoding]::GetEncoding(936).GetBytes($gbkText))
    # 追加一个压缩包，验证解压链路
    $zipSample = Join-Path $FixtureDir '样例压缩包.zip'
    Compress-Archive -Path (Join-Path $FixtureDir '测试文档.docx') -DestinationPath $zipSample -Force

    # 用包内自带的 dxf2dwg 造一个真 DWG，验证 CAD 免费方案（dwg2dxf + 便携 python）
    $dxfSrc = Join-Path $Root 'tests\e2e\fixtures\text.dxf'
    $dxf2dwg = Join-Path $PkgHome 'tools\libredwg\dxf2dwg.exe'
    $cadReady = $false
    if ((Test-Path $dxfSrc) -and (Test-Path $dxf2dwg)) {
        Copy-Item $dxfSrc (Join-Path $FixtureDir 'sample.dxf') -Force
        Push-Location $FixtureDir
        try {
            & $dxf2dwg -y -o 'sample.dwg' 'sample.dxf' 2>$null | Out-Null
        } finally { Pop-Location }
        $cadReady = Test-Path (Join-Path $FixtureDir 'sample.dwg')
    }
    Check '准备 CAD 样例（dxf2dwg 生成 dwg）' $cadReady '由包内 LibreDWG 生成'

    $pythonProc = Start-Process $python -ArgumentList @('-m', 'http.server', $FixturePort, '--bind', '127.0.0.1') `
        -WorkingDirectory $FixtureDir -PassThru -WindowStyle Hidden
    Start-Sleep -Seconds 2
    Check '样例文件服务已启动' ($null -ne $pythonProc) "http://127.0.0.1:$FixturePort/"

    # --- 3. 启动发行版 ----------------------------------------------------
    Write-Host "`n== 3. 启动发行版" -ForegroundColor Cyan
    $env:KK_SERVER_PORT    = "$ServerPort"
    $env:KK_OFFICE_PORTS   = "$OfficePorts"
    $env:KK_TRUST_HOST     = '*'
    $env:KK_NOT_TRUST_HOST = '10.*,172.16.*,192.168.*'

    $bat = Join-Path $PkgHome 'bin\startup.bat'
    # 刻意把 PATH 收窄到只有系统目录：这样如果 CAD 还能转，就证明用的是包内 python，
    # 而不是本机装的 python（防止测试环境自带依赖造成"假通过"）。
    $savedPath = $env:PATH
    $env:PATH = "$env:SystemRoot\system32;$env:SystemRoot"
    try {
        Start-Process $bat -ArgumentList 'bg' -WorkingDirectory (Split-Path $bat) -WindowStyle Hidden | Out-Null
    } finally {
        $env:PATH = $savedPath
    }

    $up = $false
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 2
        try {
            $r = Invoke-WebRequest -Uri "$base/" -UseBasicParsing -TimeoutSec 5
            if ($r.StatusCode -eq 200) { $up = $true; break }
        } catch { }
    }
    Check '服务首页返回 200' $up $base
    if (-not $up) { throw '服务未能在 120 秒内启动，请看包内 log\Ciewer.log' }

    # --- 4. 关键校验：用的是包内 LibreOffice ------------------------------
    $soffice = Get-Process -Name soffice, soffice.bin -ErrorAction SilentlyContinue |
               Where-Object { $_.Path -and $_.Path.StartsWith($PkgHome, 'OrdinalIgnoreCase') }
    Check 'LibreOffice 进程来自包内目录' ($null -ne $soffice) `
        $(if ($soffice) { ($soffice | Select-Object -First 1).Path } else { '未检测到包内 soffice 进程' })

    # --- 5. 预览链路 ------------------------------------------------------
    function Open-Preview([string]$fileUrl) {
        $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($fileUrl))
        $encoded = [uri]::EscapeDataString($b64)
        $body = ''
        for ($i = 0; $i -lt 20; $i++) {
            $resp = Invoke-WebRequest -Uri "$base/onlinePreview?url=$encoded" -UseBasicParsing -TimeoutSec 60
            $body = $resp.Content
            if ($body -notmatch '文件转换中' -and $body -notmatch '正在转换') { break }
            Start-Sleep -Milliseconds 1500
        }
        return $body
    }

    Write-Host "`n== 4. 预览链路（真实调用 LibreOffice）" -ForegroundColor Cyan
    foreach ($name in @('测试文档.docx', '测试表格.xlsx', '测试演示.pptx', '测试文档.pdf')) {
        $url = "http://127.0.0.1:$FixturePort/" + [uri]::EscapeDataString($name)
        try {
            $body = Open-Preview $url
            $ok = ($body.Length -gt 500) -and ($body -notmatch '系统暂无该文件类型预览')
            Check "预览 $name" $ok ("响应 {0} 字符" -f $body.Length)
        } catch {
            Check "预览 $name" $false $_.Exception.Message
        }
    }

    $url = "http://127.0.0.1:$FixturePort/" + [uri]::EscapeDataString('GBK编码.txt')
    try {
        $body = Open-Preview $url
        # txt.ftl 把正文 base64 后塞进 input#textData，由前端解码；这里解开再断言，
        # 能真正验证「GBK 字节 -> UTF-8 字符」的解码链路（依赖 jdk.charsets）。
        $m = [regex]::Match($body, 'id="textData"\s+value="([^"]*)"')
        $decoded = ''
        if ($m.Success -and $m.Groups[1].Value) {
            $decoded = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($m.Groups[1].Value))
        }
        Check 'GBK 文本预览无乱码' ($decoded -match '中文编码测试') 'jdk.charsets + 编码探测生效'
    } catch { Check 'GBK 文本预览无乱码' $false $_.Exception.Message }

    $url = "http://127.0.0.1:$FixturePort/" + [uri]::EscapeDataString('样例压缩包.zip')
    try {
        $body = Open-Preview $url
        Check '压缩包预览' ($body -match '压缩包') '解压链路正常'
    } catch { Check '压缩包预览' $false $_.Exception.Message }

    if ($cadReady) {
        $url = "http://127.0.0.1:$FixturePort/sample.dwg"
        try {
            $body = Open-Preview $url
            $ok = ($body.Length -gt 500) -and ($body -notmatch '转换失败') -and ($body -notmatch '无法预览')
            Check 'CAD 预览（dwg -> dxf -> pdf）' $ok ("响应 {0} 字符" -f $body.Length)
        } catch { Check 'CAD 预览（dwg -> dxf -> pdf）' $false $_.Exception.Message }

        # DXF 输入：应跳过 dwg2dxf 直接渲染（dwg2dxf 只解析 DWG，喂 DXF 会 Failed to decode file）
        $url = "http://127.0.0.1:$FixturePort/sample.dxf"
        try {
            $body = Open-Preview $url
            $ok = ($body.Length -gt 500) -and ($body -notmatch '转换失败') -and ($body -notmatch '无法预览') `
                  -and ($body -notmatch '系统暂不支持')
            Check 'CAD 预览（dxf 直接渲染）' $ok ("响应 {0} 字符" -f $body.Length)
        } catch { Check 'CAD 预览（dxf 直接渲染）' $false $_.Exception.Message }
    }

    # --- 6. 转换产物落在包内 ----------------------------------------------
    # 注意：CAD 产物后缀由 config 的 cad.preview.type 决定（默认 svg；配成 pdf 才是 .pdf），
    # 所以这里同时收 svg/pdf，不能只找 .pdf。
    $products = Get-ChildItem (Join-Path $PkgHome 'file') -Recurse -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Extension -in '.pdf', '.svg' }
    Check '转换产物写在包内 file/ 目录' ($products.Count -gt 0) ("{0} 个产物（pdf/svg）" -f $products.Count)
    if ($cadReady) {
        $cadPdf = $products | Where-Object { $_.Name -match 'dwg|sample' }
        Check 'CAD 转换产物存在（dwg2dxf + python 链路成功）' ($null -ne $cadPdf) `
            $(if ($cadPdf) { $cadPdf[0].Name } else { '未找到 dwg 对应产物' })
        $dxfPdf = $products | Where-Object { $_.Name -match 'dxf' }
        Check 'DXF 转换产物存在（跳过 dwg2dxf 直接渲染）' ($null -ne $dxfPdf) `
            $(if ($dxfPdf) { $dxfPdf[0].Name } else { '未找到 dxf 对应产物' })
    }

    # --- 7. 停止 ----------------------------------------------------------
    Write-Host "`n== 5. 停止服务" -ForegroundColor Cyan
    Start-Process (Join-Path $PkgHome 'bin\shutdown.bat') -WorkingDirectory (Join-Path $PkgHome 'bin') -Wait -WindowStyle Hidden | Out-Null
    Start-Sleep -Seconds 3
    $stillUp = $false
    try { $null = Invoke-WebRequest -Uri "$base/" -UseBasicParsing -TimeoutSec 3; $stillUp = $true } catch { }
    Check '服务已停止（端口释放）' (-not $stillUp)
    # LibreOffice 是异步退出的（JODConverter 收尾需要几秒），这里轮询等待
    $left = $null
    for ($i = 0; $i -lt 20; $i++) {
        $left = Get-Process -Name soffice, soffice.bin -ErrorAction SilentlyContinue |
                Where-Object { $_.Path -and $_.Path.StartsWith($PkgHome, 'OrdinalIgnoreCase') }
        if (-not $left) { break }
        Start-Sleep -Seconds 1
    }
    Check '无残留 LibreOffice 进程' ($null -eq $left)
}
finally {
    if ($pythonProc -and -not $pythonProc.HasExited) { Stop-Process -Id $pythonProc.Id -Force -ErrorAction SilentlyContinue }
    foreach ($p in (Get-Process -Name soffice, soffice.bin -ErrorAction SilentlyContinue |
                    Where-Object { $_.Path -and $Work -and $_.Path.StartsWith($Work, 'OrdinalIgnoreCase') })) {
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    }
    # ① 按端口收尾（最可靠）：有些 JVM 的 CommandLine 读不到，靠命令行匹配会漏，导致下次运行端口被占
    foreach ($port in @($ServerPort, $FixturePort)) {
        Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue |
            ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
    }
    # ② 再按工作目录兜底
    $javaProcs = Get-CimInstance Win32_Process -Filter "Name='java.exe'" -ErrorAction SilentlyContinue |
                 Where-Object { $_.CommandLine -and $_.CommandLine -like "*$Work*" }
    foreach ($jp in $javaProcs) { Stop-Process -Id $jp.ProcessId -Force -ErrorAction SilentlyContinue }

    Start-Sleep -Seconds 2
    if (-not $KeepWork) { Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue }
    else { Write-Host "`n工作目录保留在：$Work" -ForegroundColor Yellow }
}

Write-Host "`n== 验收结果 ==" -ForegroundColor Cyan
$results | Format-Table -AutoSize
$failed = ($results | Where-Object { $_.Result -eq 'FAIL' }).Count
if ($failed -gt 0) {
    Write-Host "$failed 项失败" -ForegroundColor Red
    exit 1
}
Write-Host "全部通过" -ForegroundColor Green
