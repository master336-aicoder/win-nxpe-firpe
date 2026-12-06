<#
.SYNOPSIS
    把 FirPE 开源 PE 系统写入 U 盘（FAT32 单分区，BIOS + UEFI 双启动）

.DESCRIPTION
    1. 校验 U 盘与 ISO 挂载点
    2. 清空目标磁盘并重建 MBR + 活动 FAT32 分区
       （FAT32 兼容性最好，BIOS/UEFI 老固件都认；PE 内最大单文件 752MB，不触发 4GB 限制）
    3. 复制 ISO 全部启动文件（BOOT / EFI / BOOTMGR / GRLDR 等）
    4. 覆盖写入自定义外置目录 \FirPE 与 \boot\drivers
    5. 校验引导文件是否到位

.PARAMETER DiskNumber
    目标 U 盘磁盘号，用 Get-Disk 查看，确认是 U 盘再填。

.PARAMETER IsoDrive
    FirPE ISO 的挂载盘符（默认 K:）。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\make_usb.ps1 -DiskNumber 3
#>
param(
    [Parameter(Mandatory = $true)][int]$DiskNumber,
    [string]$IsoDrive = "K:",
    [string]$DistRoot = "D:\cework\winpe\winpe\dist",
    [int]$BootPartGB = 30
)

$ErrorActionPreference = "Stop"
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m) }

# ---------- 1. 校验 ----------
if (-not (Test-Path "$IsoDrive\bootmgr")) { throw "ISO 未挂载或盘符不对：$IsoDrive 下找不到 bootmgr" }
if (-not (Test-Path "$DistRoot\FirPE\config.ini")) { throw "自定义目录不完整：$DistRoot\FirPE\config.ini 不存在" }

$disk = Get-Disk -Number $DiskNumber
if ($disk.BusType -ne "USB") { throw ("磁盘 {0} 不是 USB 设备（BusType={1}），已中止。" -f $DiskNumber, $disk.BusType) }
if ($disk.Size -lt 8GB) { throw ("磁盘容量 {0} GB 偏小，建议至少 8GB。" -f [math]::Round($disk.Size/1GB,1)) }

Log ("目标：Disk {0}  {1}  {2} GB  {3}" -f $disk.Number, $disk.FriendlyName, [math]::Round($disk.Size/1GB,1), $disk.BusType)

# ---------- 2. 重建分区 ----------
Log "清空磁盘（会删除该盘全部数据）"
Clear-Disk -Number $DiskNumber -RemoveData -RemoveOEM -Confirm:$false
Initialize-Disk -Number $DiskNumber -PartitionStyle MBR
# Windows 自带 Format-Volume 的 FAT32 上限是 32GB，因此启动分区只取 30GB，剩余空间留给数据分区
$part = New-Partition -DiskNumber $DiskNumber -Size ($BootPartGB * 1GB) -IsActive -AssignDriveLetter
Log ("格式化 FAT32：盘符 {0}" -f $part.DriveLetter)
Format-Volume -DriveLetter $part.DriveLetter -FileSystem FAT32 -NewFileSystemLabel "FIRPE" -Confirm:$false | Out-Null
$dst = ($part.DriveLetter + ":")
Log ("目标盘符 {0}" -f $dst)

# ---------- 3. 复制 ISO ----------
Log "复制 PE 启动文件"
$src = ($IsoDrive.TrimEnd("\") + "\")
robocopy $src $dst /E /NFL /NDL /NJH /NJS /R:1 /W:1 | Out-Null
if ($LASTEXITCODE -ge 8) { throw ("robocopy 失败，退出码 " + $LASTEXITCODE) }

# ---------- 4. 写入外置目录 ----------
Log "写入自定义外置目录 \FirPE"
robocopy "$DistRoot\FirPE" "$dst\FirPE" /E /NFL /NDL /NJH /NJS /R:1 /W:1 | Out-Null
Log "写入外置驱动目录 \boot\drivers"
if (-not (Test-Path "$dst\boot\drivers")) { New-Item -ItemType Directory -Force -Path "$dst\boot\drivers" | Out-Null }
robocopy "$DistRoot\boot\drivers" "$dst\boot\drivers" /E /NFL /NDL /NJH /NJS /R:1 /W:1 | Out-Null

# ---------- 5. 校验 ----------
Log "校验引导文件"
$checks = @("$dst\bootmgr", "$dst\boot\BCD", "$dst\boot\11PEX64.WIM", "$dst\EFI\BOOT\BOOTX64.EFI", "$dst\FirPE\config.ini")
$ok = $true
foreach ($c in $checks) {
    $e = Test-Path $c
    if (-not $e) { $ok = $false }
    Log ("  {0}  {1}" -f $(if ($e) { "OK  " } else { "MISS" }), $c)
}
Log ("\boot\drivers 内容：" + ((Get-ChildItem "$dst\boot\drivers" -File -ErrorAction SilentlyContinue).Name -join ", "))
Log ("卷信息：" + ((Get-Volume -DriveLetter $part.DriveLetter | Select-Object FileSystem,FileSystemLabel,DriveType | Out-String).Trim()))
if ($ok) { Log "完成：U 盘已可启动（BIOS: BOOTMGR / UEFI: EFI\BOOT\BOOTX64.EFI）" }
else { Log "警告：有引导文件缺失，请检查 ISO 是否完整" }
