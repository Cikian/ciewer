# =============================================================================
#  stop-office.ps1 —— 清理 Ciewer 启动的 LibreOffice 残留进程
# -----------------------------------------------------------------------------
#  为什么需要：stop-ciewer.bat / shutdown.bat 结束 Java 时，
#  Spring 的 @PreDestroy（OfficePluginManager#destroyOfficeManager）可能来不及执行，
#  jodconverter 拉起的 soffice.bin 就会一直常驻（任务管理器里能看到多个 "LibreOffice"），
#  而且它们的当前目录会锁住部署目录，导致升级/改名时提示 "Access is denied"。
#
#  识别规则（命中任一即视为"本服务的"进程，避免误杀用户自己打开的 LibreOffice）：
#    1) 正在监听 office.plugin.server.ports 里配置的 UNO 端口（默认 2001/2002）
#    2) 可执行文件位于 <部署目录>/LibreOfficePortable 下
#    3) 命令行带 -accept=...port=<配置端口>...（jodconverter 就是以这种方式启动的）
#
#  用法（脚本放在发布根目录或 bin 目录下都可以，会自行探测）：
#    powershell -NoProfile -ExecutionPolicy Bypass -File stop-office.ps1
#    powershell ... -File stop-office.ps1 -DeployRoot "D:\ciewer\Ciewer-5.0.3"
# =============================================================================
param(
    [string]$DeployRoot = '',
    [int[]]$Ports = @()
)

$ErrorActionPreference = 'SilentlyContinue'

if ([string]::IsNullOrWhiteSpace($DeployRoot)) {
    $DeployRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
}
foreach ($candidate in @($DeployRoot, (Join-Path $DeployRoot '..'))) {
    if (Test-Path -LiteralPath $candidate) {
        $DeployRoot = (Resolve-Path -LiteralPath $candidate).Path
        if (Test-Path -LiteralPath (Join-Path $DeployRoot 'config')) { break }
    }
}

function Get-ConfiguredPorts {
    param([string]$Root)

    # 环境变量优先（绿色版启动脚本就是用 KK_OFFICE_PORTS 覆盖端口的）
    $envPorts = $env:KK_OFFICE_PORTS
    if ($envPorts) {
        $parsedEnv = @()
        foreach ($part in ($envPorts -split ',')) {
            $value = 0
            if ([int]::TryParse($part.Trim(), [ref]$value) -and $value -gt 0) { $parsedEnv += $value }
        }
        if ($parsedEnv.Count -gt 0) { return $parsedEnv }
    }

    foreach ($cfg in @((Join-Path $Root 'config\application.properties'),
                       (Join-Path $Root '..\config\application.properties'))) {
        if (-not (Test-Path -LiteralPath $cfg)) { continue }
        $line = Select-String -LiteralPath $cfg -Pattern '^\s*office\.plugin\.server\.ports\s*=' |
                Select-Object -First 1
        if (-not $line) { continue }
        # 配置形如 office.plugin.server.ports = ${KK_OFFICE_PORTS:2001,2002}
        # 未注入环境变量时取占位符里的默认值，而不是把整串塞进 TryParse
        $raw = (($line.Line -split '=', 2)[1]).Trim()
        $placeholder = [regex]::Match($raw, '^\$\{[A-Za-z0-9_.]*:([^}]*)\}$')
        if ($placeholder.Success) { $raw = $placeholder.Groups[1].Value }
        $parsed = @()
        foreach ($part in ($raw -split ',')) {
            $value = 0
            if ([int]::TryParse($part.Trim(), [ref]$value) -and $value -gt 0) { $parsed += $value }
        }
        if ($parsed.Count -gt 0) { return $parsed }
    }
    return @(2001, 2002)
}

function Get-OfficeProcessIds {
    param([string[]]$OfficeHomes, [int[]]$ConfiguredPorts)

    $ids = New-Object 'System.Collections.Generic.HashSet[int]'

    # 规则 1：监听 UNO 端口的进程
    # 注意：不能见端口就杀。绿色版可能与别的 Ciewer 实例（或用户自己的 LibreOffice）
    # 共用同一批端口，只要对方的可执行路径可读且不在本包目录下，就不属于我们，直接跳过。
    foreach ($port in $ConfiguredPorts) {
        Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue |
            ForEach-Object {
                $ownerId = [int]$_.OwningProcess
                $owner = Get-CimInstance Win32_Process -Filter "ProcessId=$ownerId" -ErrorAction SilentlyContinue
                if ($null -eq $owner) { return }
                if ($owner.ExecutablePath) {
                    foreach ($home in $OfficeHomes) {
                        if ($owner.ExecutablePath.StartsWith($home, [System.StringComparison]::OrdinalIgnoreCase)) {
                            [void]$ids.Add($ownerId)
                            break
                        }
                    }
                } elseif ($owner.Name -eq 'soffice.bin' -or $owner.Name -eq 'soffice.exe') {
                    # 路径不可读（权限不足）时才按端口兜底
                    [void]$ids.Add($ownerId)
                }
            }
    }

    # 规则 2 / 3：soffice 进程（按安装路径或命令行端口）
    $sofficeProcesses = Get-CimInstance Win32_Process -Filter "Name='soffice.bin' OR Name='soffice.exe'" `
        -ErrorAction SilentlyContinue
    foreach ($process in $sofficeProcesses) {
        $matched = $false
        if ($process.ExecutablePath) {
            foreach ($home in $OfficeHomes) {
                if ($process.ExecutablePath.StartsWith($home, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $matched = $true
                    break
                }
            }
        }
        if (-not $matched -and $process.CommandLine) {
            foreach ($port in $ConfiguredPorts) {
                if ($process.CommandLine -match ('-accept=[^"]*\bport\s*=\s*' + $port + '\b')) {
                    $matched = $true
                    break
                }
            }
        }
        if ($matched) { [void]$ids.Add([int]$process.ProcessId) }
    }
    return @($ids)
}

if ($Ports.Count -eq 0) {
    $Ports = @(Get-ConfiguredPorts -Root $DeployRoot)
}

# LibreOffice 安装目录候选
#   <root>/libreoffice                           绿色版标准目录（Windows / Linux 统一）
#   <root>/LibreOfficePortable                   历史便携版外壳目录
#   <root>/LibreOfficePortable/App/libreoffice   历史便携版实际安装目录
# 同时兼容脚本被放在 <root>/bin 下调用的情况（多查一层 ..）
$officeHomes = @()
foreach ($candidate in @((Join-Path $DeployRoot 'libreoffice'),
                         (Join-Path $DeployRoot '..\libreoffice'),
                         (Join-Path $DeployRoot 'LibreOfficePortable'),
                         (Join-Path $DeployRoot '..\LibreOfficePortable'),
                         (Join-Path $DeployRoot 'LibreOfficePortable\App\libreoffice'),
                         (Join-Path $DeployRoot '..\LibreOfficePortable\App\libreoffice'))) {
    if (Test-Path -LiteralPath $candidate) {
        $officeHomes += (Resolve-Path -LiteralPath $candidate).Path
    }
}

$processIds = @(Get-OfficeProcessIds -OfficeHomes $officeHomes -ConfiguredPorts $Ports)
if ($processIds.Count -eq 0) {
    Write-Host 'No leftover LibreOffice process found.'
    exit 0
}

# ---- 第一轮：温和结束 ----
foreach ($processId in $processIds) {
    $process = Get-Process -Id $processId
    if ($process) {
        Write-Host ("Stopping LibreOffice PID {0} ({1})" -f $processId, $process.ProcessName)
        Stop-Process -Id $processId
    }
}
Start-Sleep -Seconds 2

# ---- 第二轮：强杀 ----
foreach ($processId in $processIds) {
    if (Get-Process -Id $processId) {
        Write-Host ("Force killing LibreOffice PID {0}" -f $processId)
        Stop-Process -Id $processId -Force
    }
}
Start-Sleep -Seconds 1

# ---- 第三轮：仍存活则用 taskkill 再试（Stop-Process 在某些状态下会静默失手）----
foreach ($processId in $processIds) {
    if (Get-Process -Id $processId) {
        Write-Host ("taskkill /F LibreOffice PID {0}" -f $processId)
        & taskkill /PID $processId /F 2>$null | Out-Null
    }
}
Start-Sleep -Seconds 1

$survivors = @($processIds | Where-Object { Get-Process -Id $_ })
if ($survivors.Count -gt 0) {
    Write-Warning ("这些 LibreOffice 进程仍在运行，请用管理员权限手动结束：{0}" -f ($survivors -join ', '))
    exit 1
}

Write-Host ("Leftover LibreOffice processes cleaned: {0}" -f $processIds.Count)
exit 0