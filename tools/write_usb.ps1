param(
    [Parameter(Mandatory=$true)][string]$IsoPath,
    [Parameter(Mandatory=$true)][int]$DiskNumber,
    [string]$LogFile,
    [int]$BootPartGB = 30
)

$ErrorActionPreference = "Stop"
if (-not $LogFile) { $LogFile = Join-Path $env:TEMP ("nexpe_write_{0}.log" -f (Get-Random)) }
Set-Content -Path $LogFile -Value "" -Encoding UTF8

function Log([string]$m) {
    $line = "[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

try {
    Log "开始写盘"
    if (-not (Test-Path -LiteralPath $IsoPath)) { throw "ISO 文件不存在：$IsoPath" }

    $disk = Get-Disk -Number $DiskNumber
    if ($disk.BusType -ne "USB") { throw ("磁盘 {0} 不是 USB 设备（BusType={1}），已中止" -f $DiskNumber, $disk.BusType) }
    if ($disk.Size -lt 4GB) { throw ("磁盘容量只有 {0} GB，太小" -f [math]::Round($disk.Size/1GB,1)) }
    Log ("目标磁盘：Disk {0}  {1}  {2} GB" -f $disk.Number, $disk.FriendlyName, [math]::Round($disk.Size/1GB,1))

    Log "挂载 ISO ..."
    $img = Mount-DiskImage -ImagePath $IsoPath -PassThru
    $isoDrive = $null
    foreach ($v in ($img | Get-Volume)) {
        if ($v.DriveLetter -and (Test-Path ("{0}:\bootmgr" -f $v.DriveLetter))) {
            $isoDrive = ("{0}:" -f $v.DriveLetter)
            break
        }
    }
    if (-not $isoDrive) { throw "ISO 内找不到 bootmgr，可能不是可启动的 PE 镜像" }
    Log "ISO 挂载于 $isoDrive"

    try {
        Log "清空磁盘（该盘全部数据将丢失）..."
        Clear-Disk -Number $DiskNumber -RemoveData -RemoveOEM -Confirm:$false

        Log "初始化为 MBR 分区表 ..."
        Initialize-Disk -Number $DiskNumber -PartitionStyle MBR -Confirm:$false

        $partGB = [math]::Min($BootPartGB, [math]::Floor($disk.Size/1GB) - 1)
        if ($partGB -lt 4) { $partGB = [math]::Max(4, [math]::Floor($disk.Size/1GB) - 1) }
        Log "创建活动分区 $partGB GB ..."
        $part = New-Partition -DiskNumber $DiskNumber -Size ($partGB * 1GB) -IsActive -AssignDriveLetter
        $dst = ("{0}:" -f $part.DriveLetter)

        Log "格式化 FAT32，卷标 FIRPE ..."
        Format-Volume -DriveLetter $part.DriveLetter -FileSystem FAT32 -NewFileSystemLabel "FIRPE" -Confirm:$false | Out-Null

        Log "复制启动文件到 $dst ..."
        robocopy ($isoDrive + "\") ($dst + "\") /E /NFL /NDL /NJH /NJS /R:1 /W:1 | Out-Null
        if ($LASTEXITCODE -ge 8) { throw ("robocopy 复制失败，退出码 " + $LASTEXITCODE) }

        $dist = Join-Path (Split-Path -Parent $PSScriptRoot) "dist"
        $distDir = Join-Path $dist "FirPE"
        if (Test-Path (Join-Path $distDir "config.ini")) {
            Log "写入自定义外置目录 \FirPE ..."
            robocopy $distDir ($dst + "\FirPE") /E /NFL /NDL /NJH /NJS /R:1 /W:1 | Out-Null
        }
        $drvDir = Join-Path $dist "boot\drivers"
        if (Test-Path $drvDir) {
            Log "写入外置驱动 \boot\drivers ..."
            $target = $dst + "\boot\drivers"
            if (-not (Test-Path $target)) { New-Item -ItemType Directory -Force -Path $target | Out-Null }
            robocopy $drvDir $target /E /NFL /NDL /NJH /NJS /R:1 /W:1 | Out-Null
        }

        Log "校验引导文件 ..."
        $ok = $true
        foreach ($c in @("\bootmgr", "\boot\BCD", "\boot\11PEX64.WIM", "\EFI\BOOT\BOOTX64.EFI")) {
            $e = Test-Path ($dst + $c)
            if (-not $e) { $ok = $false }
            Log ("  {0}  {1}" -f $(if ($e) { "OK  " } else { "MISS" }), $c)
        }
        $vol = Get-Volume -DriveLetter $part.DriveLetter | Select-Object FileSystem, FileSystemLabel, DriveType
        Log ("卷信息：" + (($vol | Out-String).Trim() -replace "\s+", " "))

        if ($ok) {
            Log "RESULT: OK"
            Log "写盘完成：BIOS 用 BOOTMGR，UEFI 用 EFI\BOOT\BOOTX64.EFI"
        } else {
            Log "RESULT: WARN"
            Log "有引导文件缺失，请检查 ISO 是否完整"
        }
    } finally {
        try { Dismount-DiskImage -ImagePath $IsoPath -Confirm:$false | Out-Null } catch {}
        Log "已卸载 ISO"
    }
} catch {
    Log ("错误：" + $_.Exception.Message)
    Log "RESULT: FAIL"
    exit 1
}
exit 0
