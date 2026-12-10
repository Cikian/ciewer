# =============================================================================
#  Ciewer 源码修改后「重新编译 + 重新部署」脚本
# -----------------------------------------------------------------------------
#  用法（在 PowerShell 7 / pwsh 中执行）：
#    cd E:\CProject\Open-Source\Ciewer
#    .\rebuild-and-deploy.ps1              # 只改了 Java 代码：编译后只替换 jar（最快）
#    .\rebuild-and-deploy.ps1 -Full        # 改了配置/静态资源/依赖：用完整 zip 重新部署
#    .\rebuild-and-deploy.ps1 -SkipBuild   # 已经编译过，只做部署
#
#  说明：
#   1. 本机 Ciewer 5.0.3 要求 JDK 21+，脚本固定使用 D:\Develop\jdk\jdk-25.0.1；
#      如果换机器，改下面 $JavaHome 即可。
#   2. 构建使用 settings-aliyun.xml（阿里云 Maven 镜像）。没有该文件时退回默认 settings。
#   3. 部署前会 stop 服务，并把旧 config/application.properties 和旧 jar 备份到
#      deploy\backup-yyyyMMdd-HHmmss，失败可回滚。
#   4. 默认模式只替换 bin\Ciewer-5.0.3.jar，不会覆盖 config，也不会重拷 0.7GB
#      的 LibreOfficePortable；只有 -Full 才会解压完整发行包。
# =============================================================================

param(
    [switch]$Full,
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'

$Root       = Split-Path -Parent $MyInvocation.MyCommand.Path
$Deploy     = Join-Path $Root 'deploy\Ciewer-5.0.3'
$JavaHome   = 'D:\Develop\jdk\jdk-25.0.1'
$Settings   = Join-Path $Root 'settings-aliyun.xml'
$TargetJar  = Join-Path $Root 'server\target\Ciewer-5.0.3.jar'
$TargetZip  = Join-Path $Root 'server\target\Ciewer-5.0.3.zip'
$DeployJar  = Join-Path $Deploy 'bin\Ciewer-5.0.3.jar'
$DeployConf = Join-Path $Deploy 'config\application.properties'

if (-not (Test-Path $Deploy)) {
    throw "部署目录不存在：$Deploy"
}

# ---------- 1. 编译 ----------
if (-not $SkipBuild) {
    $env:JAVA_HOME = $JavaHome
    $env:Path = "$JavaHome\bin;$env:Path"
    Write-Host "== 使用 JDK：$JavaHome" -ForegroundColor Cyan
    & "$JavaHome\bin\java.exe" -version

    Push-Location $Root
    try {
        if (Test-Path $Settings) {
            Write-Host "== mvn -s settings-aliyun.xml -B -DskipTests clean package" -ForegroundColor Cyan
            & mvn -s $Settings -B -DskipTests clean package
        } else {
            Write-Host "== mvn -B -DskipTests clean package" -ForegroundColor Cyan
            & mvn -B -DskipTests clean package
        }
        if ($LASTEXITCODE -ne 0) {
            throw "Maven 编译失败，退出码 $LASTEXITCODE。旧版本仍在部署目录，未做替换。"
        }
    } finally {
        Pop-Location
    }
}

if (-not (Test-Path $TargetJar)) {
    throw "没有找到编译产物：$TargetJar"
}

# ---------- 2. 停服务 ----------
$StopBat = Join-Path $Deploy 'stop-ciewer.bat'
if (Test-Path $StopBat) {
    Write-Host "== 停止 Ciewer" -ForegroundColor Cyan
    & $StopBat | Out-Host
    Start-Sleep -Seconds 2
}

# ---------- 3. 备份 ----------
$Stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
$Backup = Join-Path $Root "deploy\backup-$Stamp"
New-Item -ItemType Directory -Force -Path $Backup | Out-Null
Copy-Item $DeployConf (Join-Path $Backup 'application.properties') -Force
if (Test-Path $DeployJar) {
    Copy-Item $DeployJar (Join-Path $Backup 'Ciewer-5.0.3.jar') -Force
}
Write-Host "== 已备份到：$Backup" -ForegroundColor Cyan

# ---------- 4. 部署 ----------
if ($Full) {
    if (-not (Test-Path $TargetZip)) {
        throw "没有找到发行包：$TargetZip（请先执行完整 package）"
    }
    $Tmp = Join-Path $Root 'deploy\_extract'
    Remove-Item $Tmp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "== 解压完整发行包（约 0.7GB，首次较慢）" -ForegroundColor Cyan
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($TargetZip, $Tmp, $true)

    $NewRoot = Join-Path $Tmp 'Ciewer-5.0.3'
    if (-not (Test-Path $NewRoot)) {
        throw "发行包结构不符合预期：$NewRoot 不存在"
    }
    # 覆盖 bin/、LibreOfficePortable/、log/ 等；config 先覆盖再用备份恢复
    Copy-Item (Join-Path $NewRoot '*') $Deploy -Recurse -Force
    Copy-Item (Join-Path $Backup 'application.properties') $DeployConf -Force

    # 本机兜底：如果恢复出来的配置还是默认的 ${KK_TRUST_HOST:default}（空信任列表），
    # v5.0.3 会拒绝所有预览（403）。本机部署自动补成 127.0.0.1,localhost。
    $confText = Get-Content $DeployConf -Raw
    if ($confText -match '(?m)^trust\.host\s*=\s*\$\{KK_TRUST_HOST:default\}') {
        $confText = $confText -replace '(?m)^trust\.host\s*=.*$', 'trust.host = 127.0.0.1,localhost'
        Set-Content -Path $DeployConf -Value $confText -Encoding UTF8
        Write-Host "== 已补 trust.host=127.0.0.1,localhost（否则 Ciewer 会 403）" -ForegroundColor Yellow
    }

    Remove-Item $Tmp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "== 完整发行包已部署，config 已恢复为原配置" -ForegroundColor Green
} else {
    Copy-Item $TargetJar $DeployJar -Force
    Write-Host "== 已替换 jar：$DeployJar" -ForegroundColor Green
}

# ---------- 5. 启动并检查 ----------
# 直接 Start-Process 启动 java（而不是同步调用 bat）：
#   · 脚本不会因为 start /b 的句柄一直挂着而不返回；
#   · java 进程独立于当前 PowerShell，脚本退出后服务继续运行。
$JavaExe = Join-Path $JavaHome 'bin\java.exe'
$JarPath = Join-Path $Deploy 'bin\Ciewer-5.0.3.jar'
$ConfPath = Join-Path $Deploy 'config\application.properties'
$OutLog = Join-Path $Deploy 'log\Ciewer.out.log'
$ErrLog = Join-Path $Deploy 'log\Ciewer.err.log'

Write-Host "== 启动 Ciewer" -ForegroundColor Cyan
Start-Process -FilePath $JavaExe `
    -ArgumentList @("-Dspring.config.location=$ConfPath", '-jar', $JarPath) `
    -WorkingDirectory (Join-Path $Deploy 'bin') `
    -RedirectStandardOutput $OutLog `
    -RedirectStandardError $ErrLog `
    -WindowStyle Hidden | Out-Null

Write-Host "== 等待服务启动..." -ForegroundColor Cyan
$ok = $false
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Seconds 2
    try {
        $r = Invoke-WebRequest -Uri 'http://127.0.0.1:8012/' -UseBasicParsing -TimeoutSec 3
        if ($r.StatusCode -eq 200) { $ok = $true; break }
    } catch { }
}
if (-not $ok) {
    throw "启动后 60 秒内首页仍不可访问，请查看日志：$Deploy\log\Ciewer.out.log 与 Ciewer.err.log"
}

Write-Host "== 部署成功：http://127.0.0.1:8012" -ForegroundColor Green
Write-Host "== 回滚方式：把 $Backup 里的 jar / application.properties 拷回部署目录后重新启动" -ForegroundColor Yellow
