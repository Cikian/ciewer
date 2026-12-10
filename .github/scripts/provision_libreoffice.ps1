<#
    在 CI 打包机上准备内置 LibreOffice 目录树：
        <repo>/server/LibreOfficePortable/App/libreoffice/

    背景：发行版要求包内自带 LibreOffice（约 800MB），该目录太大、
    不适合进 git；本脚本在打包机上按官方二进制重建它。

    策略（按顺序尝试，任一成功即停）：
      1) 官方 Windows MSI + `msiexec /a`（administrative install，与安装版目录一致）
      2) PortableApps 便携版 .paf.exe + 7z 解包（目录结构与仓库原有便携版一致）
    下载物统一缓存在 tools/deps/lo-msi（工作流会缓存该目录，第二次起直接命中）。

    用法：pwsh -File .github/scripts/provision_libreoffice.ps1 -Version 7.5.3.2
#>
[CmdletBinding()]
param(
    [string]$Version     = '7.5.3.2',
    [string]$CacheDir    = 'tools/deps/lo-msi',
    [string]$Destination = 'server/LibreOfficePortable/App/libreoffice'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

$RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
$Cache    = [System.IO.Path]::GetFullPath((Join-Path $RepoRoot $CacheDir))
$Dest     = [System.IO.Path]::GetFullPath((Join-Path $RepoRoot $Destination))
$Extract  = Join-Path $Cache 'extract'

New-Item -ItemType Directory -Force -Path $Cache | Out-Null

function Write-Step($msg) { Write-Host "`n== $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "   $msg" -ForegroundColor Green }
function Write-Warn2($msg){ Write-Host "   $msg" -ForegroundColor Yellow }

# 在解包目录里递归找 <root>/program/soffice.exe，返回其祖父目录（即 LibreOffice 根）
function Find-LoRoot {
    param([string]$Dir)
    if (-not (Test-Path $Dir)) { return $null }
    $so = Get-ChildItem $Dir -Recurse -File -Filter 'soffice.exe' -ErrorAction SilentlyContinue |
            Where-Object { $_.Directory.Name -eq 'program' } | Select-Object -First 1
    if (-not $so) { return $null }
    return $so.Directory.Parent.FullName
}

function Save-File {
    param([string[]]$Urls, [string]$OutFile, [string]$Label)
    if (Test-Path $OutFile) { return $true }
    foreach ($u in $Urls) {
        Write-Warn2 "下载 $Label：$u"
        try {
            Invoke-WebRequest -Uri $u -OutFile "$OutFile.part" -UseBasicParsing -TimeoutSec 1800
            Move-Item "$OutFile.part" $OutFile -Force
            Write-Ok ("已下载 {0:N0} MB" -f ((Get-Item $OutFile).Length / 1MB))
            return $true
        } catch {
            Write-Warn2 "  失败：$($_.Exception.Message)"
            Remove-Item "$OutFile.part" -Force -ErrorAction SilentlyContinue
        }
    }
    return $false
}

$LoRoot = Find-LoRoot $Extract

# ---------------------------------------------------------------------------
# 策略 1：官方 MSI + msiexec /a（administrative install）
# ---------------------------------------------------------------------------
if (-not $LoRoot) {
    Write-Step "策略 1：官方 MSI administrative install（$Version）"
    $msi = Join-Path $Cache "LibreOffice_${Version}_Win_x86-64.msi"
    $msiUrls = @(
        "https://downloadarchive.documentfoundation.org/libreoffice/old/${Version}/win/x86_64/LibreOffice_${Version}_Win_x86-64.msi",
        "https://download.documentfoundation.org/libreoffice/stable/${Version}/win/x86_64/LibreOffice_${Version}_Win_x86-64.msi",
        "https://mirrors.tuna.tsinghua.edu.cn/libreoffice/libreoffice/stable/${Version}/win/x86_64/LibreOffice_${Version}_Win_x86-64.msi"
    )
    if (Save-File -Urls $msiUrls -OutFile $msi -Label 'LibreOffice MSI') {
        Remove-Item $Extract -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -ItemType Directory -Force -Path $Extract | Out-Null
        $log = Join-Path $Cache 'msiexec-admin.log'
        Remove-Item $log -Force -ErrorAction SilentlyContinue
        $msiexec = Join-Path $env:WINDIR 'System32\msiexec.exe'
        # 关键点：TARGETDIR 必须是绝对路径，否则 msiexec 会以 1603 失败
        $argList = @(
            '/a', "`"$msi`"",
            '/qn',
            "TARGETDIR=`"$Extract`"",
            'ALLUSERS=2',
            'REBOOT=ReallySuppress',
            '/l*v', "`"$log`""
        )
        Write-Warn2 'msiexec /a 解包中（约 1~3 分钟）...'
        $p = Start-Process -FilePath $msiexec -ArgumentList $argList -Wait -PassThru -NoNewWindow
        Write-Warn2 "msiexec 退出码：$($p.ExitCode)"
        if ($p.ExitCode -ne 0 -and (Test-Path $log)) {
            Write-Warn2 '—— MSI 日志最后 30 行 ——'
            Get-Content $log | Select-Object -Last 30 | ForEach-Object { Write-Host "   $_" }
            Write-Warn2 '—— 日志结束 ——'
        }
        $LoRoot = Find-LoRoot $Extract
        if ($LoRoot) { Write-Ok "策略 1 成功：$LoRoot" }
    } else {
        Write-Warn2 'MSI 下载失败，转策略 2'
    }
}

# ---------------------------------------------------------------------------
# 策略 2：PortableApps 便携版 .paf.exe + 7z 解包
# ---------------------------------------------------------------------------
if (-not $LoRoot) {
    Write-Step '策略 2：PortableApps 便携版 .paf.exe'
    $sevenZip = (Get-Command 7z -ErrorAction SilentlyContinue).Source
    if (-not $sevenZip) {
        $candidates = @("$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe")
        $sevenZip = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    }
    if (-not $sevenZip) { throw '找不到 7z，无法使用便携版解包策略' }

    # PortableApps 的版本号只到三段：7.5.3.2 -> 7.5.3
    $pafVer = ($Version -split '\.')[0..2] -join '.'
    $paf = Join-Path $Cache "LibreOfficePortable_${pafVer}_MultilingualStandard.paf.exe"
    $pafUrls = @(
        "https://downloads.sourceforge.net/portableapps/LibreOfficePortable_${pafVer}_MultilingualStandard.paf.exe",
        "https://sourceforge.net/projects/portableapps/files/LibreOffice%20Portable/LibreOfficePortable_${pafVer}_MultilingualStandard.paf.exe/download"
    )
    if (Save-File -Urls $pafUrls -OutFile $paf -Label 'LibreOffice Portable (.paf.exe)') {
        $pafDir = Join-Path $Cache 'paf-extract'
        Remove-Item $pafDir -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -ItemType Directory -Force -Path $pafDir | Out-Null
        Write-Warn2 '7z 解包便携版 ...'
        & $sevenZip x $paf "-o$pafDir" -y | Out-Null
        if ($LASTEXITCODE -ge 2) { throw "7z 解包失败，退出码 $LASTEXITCODE" }
        $LoRoot = Find-LoRoot $pafDir
        if ($LoRoot) { Write-Ok "策略 2 成功：$LoRoot" }
    }
}

if (-not $LoRoot) { throw "两种策略都没能准备出 LibreOffice 目录树（缓存目录：$Cache）" }

# ---------------------------------------------------------------------------
# 复制到仓库内约定位置
# ---------------------------------------------------------------------------
Write-Step '复制 LibreOffice 到 server/LibreOfficePortable/App/libreoffice'
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
robocopy $LoRoot $Dest /E /NFL /NDL /NJH /NJS /NP | Out-Null
$rc = $LASTEXITCODE
if ($rc -ge 8) { throw "robocopy 复制失败，退出码 $rc" }
# robocopy 的 0~3 都算成功（1 = 复制了文件）。必须清零 $LASTEXITCODE：
# Actions 用 `pwsh -Command` 调用脚本时，残留的 $LASTEXITCODE 会成为整个 step 的退出码，
# 表现为“明明复制成功、却报 Process completed with exit code 1”。
$global:LASTEXITCODE = 0

$soExe = Join-Path $Dest 'program\soffice.exe'
if (-not (Test-Path $soExe)) { throw "复制后缺少 $soExe" }
$verIni = Join-Path $Dest 'program\version.ini'
if (Test-Path $verIni) {
    $buildId = (Get-Content $verIni | Where-Object { $_ -like 'buildid=*' }) -join ' '
    $msiVer  = (Get-Content $verIni | Where-Object { $_ -like 'MsiProductVersion=*' }) -join ' '
    Write-Ok "版本：$buildId / $msiVer"
}
$size = (Get-ChildItem $Dest -Recurse -File | Measure-Object Length -Sum).Sum / 1MB
Write-Ok ("就位：{0}（{1:N0} MB）" -f $Dest, $size)
Get-ChildItem $Dest | Select-Object Name | Format-Table -AutoSize
exit 0
