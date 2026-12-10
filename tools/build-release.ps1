# ============================================================================
#  Ciewer 免安装发行版打包脚本（Windows x64 目标）
#
#  用法（在仓库根目录执行）：
#    pwsh -File tools/build-release.ps1
#    pwsh -File tools/build-release.ps1 -SkipBuild        # 复用已有 jar
#    pwsh -File tools/build-release.ps1 -FetchFonts       # 顺带下载内置字体
#    pwsh -File tools/build-release.ps1 -SkipLoProvision  # 缺少 LibreOffice 时不要自动下载
#
#  依赖缺失时基本都能自愈：JDK 21（jlink 用）、便携 Python、LibreDWG、字体（需 -FetchFonts）
#  会自动下载；Windows 的 LibreOffice 源树缺失时自动调用
#  .github/scripts/provision_libreoffice.ps1 下载官方 MSI 并 msiexec /a 解包。
#
#  产出：
#    dist/Ciewer-<version>-windows-x64.7z   （有 7z 时）
#    dist/Ciewer-<version>-windows-x64.zip  （回退）
#    dist/Ciewer-<version>-windows-x64.sha256
#
#  包内容：内置 jlink JRE 21 + 内置 LibreOffice + 应用 jar + 绿色启动脚本。
#  目标机不需要安装 Java，也不需要安装 LibreOffice。
# ============================================================================
[CmdletBinding()]
param(
    [string]$Version     = '5.1.0',
    [switch]$SkipBuild,
    [switch]$FetchFonts,
    # 内置字体目录（仓库自带，克隆即有）；-FetchFonts 只在目录为空时补下
    [string]$FontsDir    = 'assets/fonts',
    # 只同步字体就退出，不做编译/打包（预热依赖或单独修字体时用）
    [switch]$FetchFontsOnly,
    [string]$DepsDir = 'tools/deps',
    [switch]$KeepStaging,
    # 内置 CAD 免费方案依赖（LibreDWG dwg2dxf + 便携 Python/ezdxf/pymupdf）。
    # 默认开启；如只想出精简包可加 -SkipCad（此时 CAD 需宿主机自备，或改用 aspose-cad）。
    [switch]$SkipCad,
    [string]$LibreDwgVersion = '0.14',
    [string]$PyVersion       = '3.12.10',
    # ---- 内置 LibreOffice（Windows 侧需要一棵 LibreOffice 目录树）----
    # 树不存在时（刚 clone / 手工删过 server/LibreOfficePortable）默认自动调用
    # .github/scripts/provision_libreoffice.ps1 下载官方 MSI 并解包；
    # 离线或锁定环境可加 -SkipLoProvision 保持“缺失即报错”的旧行为。
    [switch]$SkipLoProvision,
    [string]$LoVersion         = '7.5.3.2',
    [string]$LoProvisionScript = '.github/scripts/provision_libreoffice.ps1',
    # ---- Maven 相关（不写死，按机器走）----
    # 空 = 自动：$env:MAVEN_SETTINGS → 本机 ~/.m2/settings.xml → 仓库 settings-aliyun.xml
    [string]$MavenSettings  = '',
    # 空 = 自动：$env:MAVEN_REPO_LOCAL，否则交给 settings.xml 里的 <localRepository>
    [string]$MavenRepoLocal = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

$Root      = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$PkgName   = "Ciewer-$Version-windows-x64"
$DistDir   = Join-Path $Root 'dist'
$StageRoot = Join-Path $DistDir 'staging'
$Stage     = Join-Path $StageRoot $PkgName
$FontsSrc  = if ([System.IO.Path]::IsPathRooted($FontsDir)) { $FontsDir } else { Join-Path $Root $FontsDir }

function Write-Step($msg) { Write-Host "`n== $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "   $msg" -ForegroundColor Green }
function Write-Warn2($msg){ Write-Host "   $msg" -ForegroundColor Yellow }

function Sync-Fonts {
    param([string]$Dir, [switch]$Download)
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    if (-not $Download) { return }
    # 仓库已自带字体（assets/fonts，OFL 授权可商用再分发），克隆即有；这里只是目录为空时的补网兜底。
    # 采用可变字重（VF）TTF，LibreOffice 按默认字重渲染，体积比全家桶小很多。
    $fontList = @(
        @{ Name = 'NotoSansSC-VF.ttf';  Url = 'https://raw.githubusercontent.com/google/fonts/main/ofl/notosanssc/NotoSansSC%5Bwght%5D.ttf' },
        @{ Name = 'NotoSerifSC-VF.ttf'; Url = 'https://raw.githubusercontent.com/google/fonts/main/ofl/notoserifsc/NotoSerifSC%5Bwght%5D.ttf' },
        @{ Name = 'LICENSE-OFL.txt';    Url = 'https://raw.githubusercontent.com/google/fonts/main/ofl/notosanssc/OFL.txt' }
    )
    foreach ($item in $fontList) {
        $dest = Join-Path $Dir $item.Name
        if ((Test-Path $dest) -and ((Get-Item $dest).Length -gt 1KB)) { continue }
        Write-Warn2 "下载字体 $($item.Name) ..."
        try {
            Invoke-WebRequest -Uri $item.Url -OutFile $dest -UseBasicParsing -TimeoutSec 900
        } catch {
            Write-Warn2 "字体下载失败（可自行把 ttf/otf 放进 $Dir）：$($_.Exception.Message)"
            Remove-Item $dest -Force -ErrorAction SilentlyContinue
        }
    }
}

# -FetchFontsOnly：只同步字体，不做编译/打包（预热依赖、或单独修字体时用）
if ($FetchFontsOnly) {
    Write-Step '仅同步字体（-FetchFontsOnly）'
    Sync-Fonts -Dir $FontsSrc -Download:$FetchFonts
    $n = @(Get-ChildItem $FontsSrc -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.ttf', '.otf', '.ttc' }).Count
    Write-Ok "字体目录：$FontsSrc（$n 个字体文件）"
    if ($n -eq 0) { Write-Warn2 '目录里没有字体；可用 -FetchFonts 下载，或手工放入 ttf/otf'; exit 1 }
    exit 0
}

# ---------------------------------------------------------------------------
# 1. 准备 JDK 21（jlink 需要带 jmods 的完整 JDK）
# ---------------------------------------------------------------------------
Write-Step '准备 JDK 21（用于 jlink）'

function Resolve-Jdk21 {
    param([string]$DepsDir)
    New-Item -ItemType Directory -Force -Path $DepsDir | Out-Null

    # 已解压过就直接复用（解压完成后 JDK 会被挪到 DepsDir 根下，便于下次命中）
    $candidates = @()
    $candidates += Get-ChildItem $DepsDir -Directory -ErrorAction SilentlyContinue
    $extractDir = Join-Path $DepsDir 'jdk21-extract'
    $candidates += Get-ChildItem $extractDir -Directory -ErrorAction SilentlyContinue
    foreach ($d in $candidates) {
        if ($d.Name -like 'jdk-21*' -and (Test-Path (Join-Path $d.FullName 'bin\java.exe'))) {
            return $d.FullName
        }
    }
    # 本机已装 JDK 21 也可复用
    if ($env:JAVA_HOME -and (Test-Path (Join-Path $env:JAVA_HOME 'jmods'))) {
        $v = & (Join-Path $env:JAVA_HOME 'bin\java.exe') -version 2>&1 | Select-Object -First 1
        if ("$v" -match '"(21\.|22\.|23\.|24\.|25\.)') { return $env:JAVA_HOME }
    }

    $zip = Join-Path $DepsDir 'temurin21-jdk-win-x64.zip'
    if (-not (Test-Path $zip)) {
        Write-Warn2 '下载 Temurin JDK 21 (约 190MB) ...'
        $url = 'https://api.adoptium.net/v3/binary/latest/21/ga/windows/x64/jdk/hotspot/normal/eclipse?project=jdk'
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 1800
    }
    Write-Warn2 '解压 JDK ...'
    $expand = Join-Path $DepsDir 'jdk21-extract'
    if (Test-Path $expand) { Remove-Item $expand -Recurse -Force }
    Expand-Archive -Path $zip -DestinationPath $expand -Force
    $jdk = Get-ChildItem $expand -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'bin\java.exe') } | Select-Object -First 1
    if (-not $jdk) { throw "解压后的 JDK 结构不符合预期：$expand" }
    # 挪到 DepsDir 根下，后续构建可直接命中复用分支
    $target = Join-Path $DepsDir $jdk.Name
    if (-not (Test-Path $target)) { Move-Item $jdk.FullName $target }
    Remove-Item $expand -Recurse -Force -ErrorAction SilentlyContinue
    return $target
}

$JdkHome = Resolve-Jdk21 -DepsDir (Join-Path $Root $DepsDir)
Write-Ok "JDK: $JdkHome"

# ---------------------------------------------------------------------------
# 2. 构建 jar
# ---------------------------------------------------------------------------
Write-Step '构建应用 jar'
$Jar = Get-ChildItem (Join-Path $Root 'server\target') -Filter "Ciewer-$Version.jar" -ErrorAction SilentlyContinue |
       Select-Object -First 1

if (-not $SkipBuild -or -not $Jar) {
    $env:JAVA_HOME = $JdkHome
    $env:Path      = "$JdkHome\bin;$env:Path"
    Push-Location $Root
    try {
        # Maven 设置 / 本地仓库：优先用本机已有配置，仓库自带的 settings-aliyun.xml 只是兜底
        # （否则会把开发机自己的 <localRepository> 和私服镜像顶掉，依赖被重新下载到 ~/.m2）。
        # 优先级：显式参数 > 环境变量 MAVEN_SETTINGS / MAVEN_REPO_LOCAL > 本机 ~/.m2/settings.xml > 仓库 settings-aliyun.xml
        $mvnSettings = ''
        if ($MavenSettings) {
            $mvnSettings = $MavenSettings
        } elseif ($env:MAVEN_SETTINGS) {
            $mvnSettings = $env:MAVEN_SETTINGS
        } elseif (Test-Path (Join-Path $HOME '.m2\settings.xml')) {
            $mvnSettings = ''          # 用 Maven 默认，它会读本机 settings.xml
        } else {
            $alias = Join-Path $Root 'settings-aliyun.xml'
            if (Test-Path $alias) { $mvnSettings = $alias }
        }
        $repoLocal = ''
        if ($MavenRepoLocal) { $repoLocal = $MavenRepoLocal }
        elseif ($env:MAVEN_REPO_LOCAL) { $repoLocal = $env:MAVEN_REPO_LOCAL }

        $mvnArgs = @()
        if ($mvnSettings) {
            Write-Ok "Maven settings: $mvnSettings"
            $mvnArgs += @('-s', $mvnSettings)
        } else {
            Write-Ok 'Maven settings: 本机默认（~/.m2/settings.xml）'
        }
        if ($repoLocal) {
            Write-Ok "Maven 本地仓库: $repoLocal"
            $mvnArgs += "-Dmaven.repo.local=$repoLocal"
        }

        & mvn @mvnArgs -B -DskipTests -pl server package
        if ($LASTEXITCODE -ne 0) { throw "Maven 构建失败，退出码 $LASTEXITCODE" }
    } finally { Pop-Location }
    $Jar = Get-ChildItem (Join-Path $Root 'server\target') -Filter "Ciewer-$Version.jar" | Select-Object -First 1
}
if (-not $Jar) { throw "没有找到 jar：server\target\Ciewer-$Version.jar" }
Write-Ok ("jar: {0} ({1:N0} MB)" -f $Jar.Name, ($Jar.Length / 1MB))

# ---------------------------------------------------------------------------
# 3. 组装目录骨架
# ---------------------------------------------------------------------------
Write-Step '组装包目录'
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
# 注意：jre/ 由 jlink 创建，libreoffice/ 由 robocopy 创建，这里不要预建（jlink 要求输出目录不存在）
foreach ($sub in @('bin', 'config', 'log', 'file', 'data\tmp', 'data\home', 'fonts')) {
    New-Item -ItemType Directory -Force -Path (Join-Path $Stage $sub) | Out-Null
}

# --- 3.1 jar ---
Copy-Item $Jar.FullName (Join-Path $Stage "bin\$($Jar.Name)") -Force

# --- 3.2 启动/停止脚本（发行版只需要这几个） ---
$binScripts = @('startup.bat', 'shutdown.bat', 'stop-office.ps1')
foreach ($s in $binScripts) {
    $src = Join-Path $Root "server\src\main\bin\$s"
    if (-not (Test-Path $src)) { throw "缺少脚本：$src" }
    Copy-Item $src (Join-Path $Stage "bin\$s") -Force
}
Write-Ok "脚本: $($binScripts -join ', ')"

# --- 3.3 配置 ---
Copy-Item (Join-Path $Root 'server\src\main\config\application.properties') (Join-Path $Stage 'config\application.properties') -Force
$ftl = Join-Path $Root 'server\src\main\config\freemarker_implicit.ftl'
if (Test-Path $ftl) { Copy-Item $ftl (Join-Path $Stage 'config\freemarker_implicit.ftl') -Force }

# 发行版默认不杀用户已有的 soffice（详见 OfficePluginManager）
$confPath = Join-Path $Stage 'config\application.properties'
$conf = Get-Content $confPath -Raw
$conf = $conf -replace '(?m)^office\.plugin\.kill\.existing\.process\s*=.*$',
                       'office.plugin.kill.existing.process = ${KK_OFFICE_KILL_EXISTING:false}'
if (-not $SkipCad) {
    # 包内已内置 LibreDWG + 便携 Python，默认走免费 CAD 方案（无水印、无需授权）
    $conf = $conf -replace '(?m)^cad\.conversionmodule\s*=.*$', 'cad.conversionmodule = 3'
}
Set-Content -Path $confPath -Value $conf -Encoding UTF8
Write-Ok '配置: kill.existing.process 默认 false'
if (-not $SkipCad) { Write-Ok '配置: cad.conversionmodule = 3（使用包内 LibreDWG + 便携 Python）' }

# ---------------------------------------------------------------------------
# 4. jlink 生成精简 JRE
# ---------------------------------------------------------------------------
Write-Step 'jlink 生成内置 JRE'
$modules = @(
    'java.base', 'java.compiler', 'java.desktop', 'java.instrument', 'java.logging',
    'java.management', 'java.naming', 'java.net.http', 'java.prefs', 'java.rmi',
    'java.scripting', 'java.security.jgss', 'java.security.sasl', 'java.sql',
    'java.transaction.xa', 'java.xml', 'java.xml.crypto',
    'jdk.charsets', 'jdk.crypto.ec', 'jdk.localedata', 'jdk.management',
    'jdk.naming.dns', 'jdk.unsupported', 'jdk.zipfs'
) -join ','

$jlink = Join-Path $JdkHome 'bin\jlink.exe'
& $jlink --add-modules $modules --strip-debug --no-header-files --no-man-pages `
         --compress=zip-6 --output (Join-Path $Stage 'jre')
if ($LASTEXITCODE -ne 0) { throw "jlink 失败，退出码 $LASTEXITCODE" }
$jreSize = (Get-ChildItem (Join-Path $Stage 'jre') -Recurse -File | Measure-Object Length -Sum).Sum / 1MB
Write-Ok ("jre: {0:N0} MB ({1} 个模块)" -f $jreSize, ($modules -split ',').Count)

# ---------------------------------------------------------------------------
# 5. 内置 LibreOffice
#
#    Windows 侧需要一棵 LibreOffice 目录树（默认取仓库里的
#    server/LibreOfficePortable/App/libreoffice）。若这棵树不在——刚 clone、
#    或手工删过 server/LibreOfficePortable——默认自动调用
#    .github/scripts/provision_libreoffice.ps1 下载官方 MSI 并 msiexec /a 解包，
#    免去“打包前先去 PortableApps 手工解压”的一步；-SkipLoProvision 可关闭该行为。
# ---------------------------------------------------------------------------
Write-Step '内置 LibreOffice'
$loSrc = Join-Path $Root 'server\LibreOfficePortable\App\libreoffice'
$soExe = Join-Path $loSrc 'program\soffice.exe'
if (-not (Test-Path $soExe)) {
    if ($SkipLoProvision) {
        throw "没有找到 LibreOffice：$soExe（已指定 -SkipLoProvision；请手工准备该目录，或去掉该开关让脚本自动下载）"
    }
    # 允许传相对仓库根的路径（默认）或绝对路径
    $provision = if ([System.IO.Path]::IsPathRooted($LoProvisionScript)) {
        $LoProvisionScript
    } else {
        Join-Path $Root $LoProvisionScript
    }
    if (-not (Test-Path $provision)) {
        throw "没有找到 LibreOffice：$soExe，且找不到自动准备脚本 $provision（可用 -LoProvisionScript 指定，或手工准备该目录）"
    }
    Write-Warn2 "缺少 LibreOffice 源树，自动调用 provision_libreoffice.ps1 -Version $LoVersion"
    Write-Warn2 '  首次会下载官方 MSI（约 343MB）并解包到约 1.5GB，需要 5~8 分钟；下载缓存见 tools/deps/lo-msi'
    & $provision -Version $LoVersion
    $provRc = $LASTEXITCODE
    if (-not (Test-Path $soExe)) {
        throw "自动准备 LibreOffice 失败（provision 退出码 $provRc）：$soExe 仍不存在"
    }
    Write-Ok 'LibreOffice 源树已就绪（自动准备）'
}
$loDst = Join-Path $Stage 'libreoffice'
Write-Warn2 '复制 LibreOffice（约 800MB，需要一两分钟）...'
$rc = Start-Process robocopy -ArgumentList @("`"$loSrc`"", "`"$loDst`"", '/E', '/NFL', '/NDL', '/NJH', '/NJS', '/NP') `
        -Wait -PassThru -NoNewWindow
if ($rc.ExitCode -ge 8) { throw "robocopy 复制 LibreOffice 失败，退出码 $($rc.ExitCode)" }
Write-Ok 'libreoffice: program/soffice.exe 就位'

# ---------------------------------------------------------------------------
# 6. 内置字体（放进 LibreOffice 自带字体目录，两个平台都生效）
# ---------------------------------------------------------------------------
Write-Step '内置字体'
Sync-Fonts -Dir $FontsSrc -Download:$FetchFonts

$fontFiles = @()
if (Test-Path $FontsSrc) {
    $fontFiles = Get-ChildItem $FontsSrc -File | Where-Object { $_.Extension -in '.ttf', '.otf', '.ttc' }
}
if ($fontFiles.Count -eq 0) {
    Write-Warn2 "没有内置字体（$FontsDir 为空）。Office 转 PDF 可能跑版。"
    Write-Warn2 '  可用 -FetchFonts 下载，或手工把 ttf/otf 放进该目录后重跑本脚本。'
} else {
    $loFontDir = Join-Path $Stage 'libreoffice\share\fonts\truetype\ciewer'
    New-Item -ItemType Directory -Force -Path $loFontDir | Out-Null
    foreach ($f in $fontFiles) {
        Copy-Item $f.FullName $loFontDir -Force
        Copy-Item $f.FullName (Join-Path $Stage 'fonts') -Force
    }
    # 授权文件一并随包分发
    Get-ChildItem $FontsSrc -File | Where-Object { $_.Extension -in '.txt', '.md' } |
        ForEach-Object { Copy-Item $_.FullName (Join-Path $Stage 'fonts') -Force }
    Write-Ok ("字体: {0} 个，已装入 libreoffice\share\fonts\truetype\ciewer" -f $fontFiles.Count)
}

# ---------------------------------------------------------------------------
# 7. 内置 CAD 免费方案依赖（LibreDWG dwg2dxf + 便携 Python + ezdxf/pymupdf）
#
#    背景：cad.conversionmodule=3（免费方案）需要外部两步：
#      DWG --dwg2dxf--> DXF --python(dxf2pdf.py)--> PDF
#    这两个依赖默认都不在宿主机上，必须随包提供，否则预览 dwg 会报
#    "Cannot run program \"dwg2dxf.exe\": CreateProcess error=2"。
#
#    注意：不能放进 <包根>/file/libredwg —— 每日 3 点的缓存清理会
#    deleteDirectory(file.dir) 把整个 file/ 删掉。所以统一放 <包根>/tools 与 <包根>/python，
#    由启动脚本注入 KK_CAD_FREE_DWG2DXF / KK_CAD_FREE_PYTHON。
# ---------------------------------------------------------------------------
if (-not $SkipCad) {
    Write-Step '内置 CAD 免费方案依赖（LibreDWG + 便携 Python）'

    # ---- 7.1 LibreDWG：dwg2dxf.exe + 依赖 DLL ----
    $lwHome = Join-Path $Root 'tools\deps\libredwg-extract'
    $lwZip  = Join-Path $Root "tools\deps\libredwg-$LibreDwgVersion-win64.zip"
    if (-not (Test-Path (Join-Path $lwHome 'dwg2dxf.exe'))) {
        if (-not (Test-Path $lwZip)) {
            Write-Warn2 "下载 LibreDWG $LibreDwgVersion (win64, 约 12MB) ..."
            $url = "https://github.com/LibreDWG/libredwg/releases/download/$LibreDwgVersion/libredwg-$LibreDwgVersion-win64.zip"
            Invoke-WebRequest -Uri $url -OutFile $lwZip -UseBasicParsing -TimeoutSec 900
        }
        Remove-Item $lwHome -Recurse -Force -ErrorAction SilentlyContinue
        Expand-Archive -Path $lwZip -DestinationPath $lwHome -Force
    }
    $lwStage = Join-Path $Stage 'tools\libredwg'
    New-Item -ItemType Directory -Force -Path $lwStage | Out-Null
    Copy-Item (Join-Path $lwHome 'dwg2dxf.exe') $lwStage -Force
    foreach ($extra in @('dxf2dwg.exe', 'dwgread.exe', 'dwg2SVG.exe')) {
        $p = Join-Path $lwHome $extra
        if (Test-Path $p) { Copy-Item $p $lwStage -Force }
    }
    Get-ChildItem $lwHome -Filter '*.dll' | ForEach-Object { Copy-Item $_.FullName $lwStage -Force }
    $lwReadme = @"
LibreDWG $LibreDwgVersion (GNU LibreDWG, GPLv3) - https://github.com/LibreDWG/libredwg
本目录仅包含 Ciewer CAD 免费预览所需的命令行工具（dwg2dxf 等）及其运行库。
许可证：GPL-3.0，源码见 https://github.com/LibreDWG/libredwg/releases/tag/$LibreDwgVersion
"@
    Set-Content -Path (Join-Path $lwStage 'README-LICENSE.txt') -Value $lwReadme -Encoding utf8BOM
    Write-Ok ('LibreDWG: ' + ((& (Join-Path $lwStage 'dwg2dxf.exe') --version 2>&1) | Select-Object -First 1))

    # ---- 7.2 便携 Python（ezdxf + pymupdf）----
    $pyDeps = Join-Path $Root 'tools\deps\python-win'
    $pyReady = Join-Path $pyDeps '.ciewer-cad-ready'
    if (-not (Test-Path $pyReady)) {
        Write-Warn2 '准备便携 Python（首次约 2~4 分钟）...'
        $pyZip = Join-Path $Root "tools\deps\python-$PyVersion-embed-amd64.zip"
        if (-not (Test-Path $pyZip)) {
            Invoke-WebRequest -Uri "https://www.python.org/ftp/python/$PyVersion/python-$PyVersion-embed-amd64.zip" `
                -OutFile $pyZip -UseBasicParsing -TimeoutSec 900
        }
        Remove-Item $pyDeps -Recurse -Force -ErrorAction SilentlyContinue
        Expand-Archive -Path $pyZip -DestinationPath $pyDeps -Force

        # 打开 site，让 site-packages 生效
        $pth = Get-ChildItem $pyDeps -Filter 'python*._pth' | Select-Object -First 1
        if ($pth) {
            (Get-Content $pth.FullName) -replace '^#\s*import site', 'import site' |
                Set-Content $pth.FullName -Encoding ascii
        }

        # 装 pip → 装依赖 → 再把 pip 自身删掉（省 ~10MB）
        $getPip = Join-Path $Root 'tools\deps\get-pip.py'
        if (-not (Test-Path $getPip)) {
            Invoke-WebRequest -Uri 'https://bootstrap.pypa.io/get-pip.py' -OutFile $getPip -UseBasicParsing -TimeoutSec 300
        }
        $pyExe = Join-Path $pyDeps 'python.exe'
        & $pyExe $getPip --no-warn-script-location | Out-Null
        # pymupdf 固定 1.24.x：2.x 会拖进 onnxruntime/pymupdf-layout 等，体积翻倍
        & $pyExe -m pip install --no-warn-script-location --disable-pip-version-check `
            'ezdxf' 'pymupdf==1.24.14' 'pillow' | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "pip 安装 CAD 依赖失败，退出码 $LASTEXITCODE" }
        Remove-Item (Join-Path $pyDeps 'Lib\site-packages\pip*') -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $pyDeps 'Scripts') -Recurse -Force -ErrorAction SilentlyContinue
        Get-ChildItem $pyDeps -Recurse -Filter '__pycache__' -Directory -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -ItemType File -Path $pyReady -Force | Out-Null
    }
    $pyStage = Join-Path $Stage 'python'
    $rc = Start-Process robocopy -ArgumentList @("`"$pyDeps`"", "`"$pyStage`"", '/E', '/NFL', '/NDL', '/NJH', '/NJS', '/NP') `
            -Wait -PassThru -NoNewWindow
    if ($rc.ExitCode -ge 8) { throw "复制便携 Python 失败，退出码 $($rc.ExitCode)" }
    $pyExeStage = Join-Path $pyStage 'python.exe'
    & $pyExeStage -c "import ezdxf, fitz, PIL; print('cad deps ok')" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw '便携 Python 依赖自检失败（import ezdxf/fitz/PIL）' }
    $pySize = (Get-ChildItem $pyStage -Recurse -File | Measure-Object Length -Sum).Sum / 1MB
    Write-Ok ("便携 Python: ezdxf + pymupdf + pillow 就绪（{0:N0} MB）" -f $pySize)
} else {
    Write-Step '内置 CAD 免费方案依赖 —— 已跳过（-SkipCad）'
    Write-Warn2 'CAD 预览将依赖宿主机自备 dwg2dxf + python(ezdxf/pymupdf/pillow)，或把 cad.conversionmodule 改为 1（aspose-cad，未授权有水印）'
}

# ---------------------------------------------------------------------------
# 8. 说明文件
# ---------------------------------------------------------------------------
Write-Step '生成说明文件'
$readme = @"
Ciewer $Version 免安装发行版（Windows x64）—— 使用说明
=================================================

一、启动
  1. 双击 bin\startup.bat          前台启动，控制台实时显示日志
  2. 或 bin\startup.bat bg         后台启动，日志写入 log\Ciewer.log
  3. 浏览器访问 http://127.0.0.1:8012/

二、停止
  双击 bin\shutdown.bat

三、本包特性
  * 内置 Java 运行时（jre\）与 LibreOffice（libreoffice\），目标机无需安装任何依赖
  * 内置 CAD 免费方案的 dwg2dxf 与便携 Python（见第四节），dwg/dxf 预览开箱即用
  * 所有运行数据都在包内：file\（预览缓存）、log\（日志）、data\（Office 用户配置与临时文件）
  * 不写注册表、不改系统 PATH、不安装服务
  * 整个目录可整体复制、改名、换盘符、放到 U 盘（建议用 NTFS/exFAT 且可写）

四、CAD 预览（dwg/dxf）
  本包已内置 CAD 免费方案的两个外部依赖：
    * tools\libredwg\dwg2dxf.exe   （GNU LibreDWG，DWG -> DXF，GPLv3）
    * python\python.exe            （便携 Python + ezdxf/pymupdf）
  启动脚本会自动注入 KK_CAD_FREE_DWG2DXF / KK_CAD_FREE_PYTHON 指向这两个位置。
  若 CAD 预览报错，看 log\Ciewer.log 中 "CAD免费方案转换执行失败" 的详细原因。
  提示：tools\ 与 python\ 千万不要挪到 file\ 下面 —— 每日缓存清理会删掉整个 file\。

五、常见配置（改 config\application.properties，或用环境变量）
  KK_SERVER_PORT       服务端口，默认 8012
  KK_OFFICE_PORTS      LibreOffice 进程端口，默认 2001,2002
  KK_OFFICE_PREVIEW_TYPE   Office 预览模式：pdf（默认）或 image
  KK_CAD_PREVIEW_TYPE  CAD 预览输出：svg / pdf / tif（conversionmodule=3 时固定 pdf）
  trust.host           受信域名，留空表示不限制

六、排障
  * 启动黑窗一闪而过：把 bat 拖进 cmd 窗口执行，可直接看到报错
  * 端口被占用：设置环境变量 KK_SERVER_PORT 换端口
  * Office 文档预览空白/转圈：先看 log\Ciewer.log 是否有 LibreOffice 启动错误
  * CAD 预览失败：确认 tools\libredwg\dwg2dxf.exe 与 python\python.exe 存在
  * 包目录不可写（如放在只读共享盘）：启动脚本会自动改用 %LOCALAPPDATA%\Ciewer 存数据

七、版本
  Ciewer $Version / 构建时间 $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
"@
# 文件名保持 ASCII（README.txt）：中文文件名在不同解压工具下容易出现乱码，
# 内容用 UTF-8 BOM 写，记事本打开中文不乱码。
Set-Content -Path (Join-Path $Stage 'README.txt') -Value $readme -Encoding utf8BOM
Write-Ok 'README.txt'

# ---------------------------------------------------------------------------
# 8. 打包
# ---------------------------------------------------------------------------
Write-Step '打包'
New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
$sevenZip = (Get-Command 7z -ErrorAction SilentlyContinue).Source
$tarExe   = (Get-Command tar -ErrorAction SilentlyContinue).Source

if ($sevenZip) {
    $out = Join-Path $DistDir "$PkgName.7z"
    if (Test-Path $out) { Remove-Item $out -Force }
    Push-Location $StageRoot
    try { & $sevenZip a -t7z -mx=5 $out $PkgName | Out-Null } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw "7z 打包失败" }
} elseif ($tarExe) {
    $out = Join-Path $DistDir "$PkgName.zip"
    if (Test-Path $out) { Remove-Item $out -Force }
    Push-Location $StageRoot
    try { & $tarExe -a -c -f $out $PkgName } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw "tar/zip 打包失败" }
} else {
    $out = Join-Path $DistDir "$PkgName.zip"
    if (Test-Path $out) { Remove-Item $out -Force }
    Compress-Archive -Path $Stage -DestinationPath $out -CompressionLevel Optimal
}
Write-Ok ("输出: {0} ({1:N0} MB)" -f $out, ((Get-Item $out).Length / 1MB))

$hash = (Get-FileHash $out -Algorithm SHA256).Hash
Set-Content -Path "$out.sha256" -Value "$hash  $(Split-Path $out -Leaf)" -Encoding ASCII

if (-not $KeepStaging) { Remove-Item $Stage -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host "`n发行版构建完成：$out" -ForegroundColor Green
Write-Host "SHA256: $hash" -ForegroundColor Green
# 显式 exit 0：脚本内调用过 mvn / robocopy / 7z 等原生命令，Actions 用 `pwsh -Command` 调用时
# 残留的 $LASTEXITCODE（例如 robocopy 的 1 = 复制成功）会被当成 step 退出码，导致假失败。
exit 0
