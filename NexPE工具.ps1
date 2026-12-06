param([switch]$SelfTest, [string]$Shot)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

trap {
    try { [void][System.Windows.Forms.MessageBox]::Show(($_ | Out-String), "NexPE 工具箱 - 运行出错") } catch { }
    exit 1
}

# ---------------------------------------------------------------- 基础路径
$script:ROOT     = if ($PSScriptRoot) { $PSScriptRoot }
                   elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path }
                   else { (Get-Location).Path }
$script:PY       = Join-Path $script:ROOT "tools\python\python.exe"
$script:MAKE     = Join-Path $script:ROOT "tools\make_iso.py"
$script:VERIFY   = Join-Path $script:ROOT "tools\verify_iso.py"
$script:WRITE    = Join-Path $script:ROOT "tools\write_usb.ps1"
$script:ISO_DIR  = Join-Path $script:ROOT "iso"
$script:DIST     = Join-Path $script:ROOT "dist"
$script:ISOROOT  = Join-Path $script:ROOT "iso_root"
$script:OUTDIR   = Join-Path $script:ROOT "output"

if (-not (Test-Path $script:OUTDIR)) { New-Item -ItemType Directory -Force -Path $script:OUTDIR | Out-Null }

$script:proc           = $null
$script:outLog         = $null
$script:errLog         = $null
$script:lastLogText    = ""
$script:currentAction  = ""
$script:diskMap        = @{}

# ---------------------------------------------------------------- 辅助函数
function Add-Log([string]$msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $msg
    $script:txtLog.AppendText($line + "`r`n")
    $script:txtLog.SelectionStart = $script:txtLog.TextLength
    $script:txtLog.ScrollToCaret()
    [System.Windows.Forms.Application]::DoEvents()
}

function Set-Status([string]$text, [string]$color = "Black") {
    $script:lblStatus.Text = $text
    try { $script:lblStatus.ForeColor = [System.Drawing.Color]::FromName($color) } catch { }
}

function Update-IsoList {
    $script:cbIso.Items.Clear()
    if (-not (Test-Path $script:ISO_DIR)) {
        try { New-Item -ItemType Directory -Force -Path $script:ISO_DIR | Out-Null } catch { }
    }
    if (Test-Path $script:ISO_DIR) {
        Get-ChildItem $script:ISO_DIR -Filter *.iso -File -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object {
            [void]$script:cbIso.Items.Add($_.FullName)
        }
    }
    if ($script:cbIso.Items.Count -gt 0) {
        $script:cbIso.SelectedIndex = 0
    } else {
        $script:cbIso.Text = "（iso 文件夹里没有 ISO，请放进去后重开，或点「浏览…」选择）"
        Add-Log ("iso 文件夹为空：" + $script:ISO_DIR)
    }
}

function Update-DiskList {
    $script:cbDisk.Items.Clear()
    $script:diskMap = @{}
    try {
        Get-Disk | Where-Object { $_.BusType -eq "USB" } | Sort-Object Number | ForEach-Object {
            $txt = "Disk {0} | {1:N1} GB | {2}" -f $_.Number, ($_.Size / 1GB), $_.FriendlyName
            [void]$script:cbDisk.Items.Add($txt)
            $script:diskMap[$txt] = $_.Number
        }
    } catch { }
    if ($script:cbDisk.Items.Count -gt 0) { $script:cbDisk.SelectedIndex = 0 }
    else { Add-Log "未检测到 USB 磁盘，请插入 U 盘后点「刷新」" }
}

function Get-OutputIsoPath {
    $dir = $script:tbOut.Text.Trim()
    if (-not $dir) { $dir = $script:OUTDIR }
    $base = "NexPE_" + (Get-Date -Format "yyyyMMdd_HHmmss")
    $p = Join-Path $dir ($base + ".iso")
    $i = 2
    while (Test-Path $p) {
        $p = Join-Path $dir ("{0}_{1}.iso" -f $base, $i)
        $i++
    }
    return $p
}

# 子进程输出可能是 UTF-8（Python）或 GBK（PowerShell），自动识别，避免界面乱码
function Read-LogFile([string]$path) {
    try {
        $bytes = [System.IO.File]::ReadAllBytes($path)
        if ($bytes.Length -eq 0) { return "" }
        $utf8 = New-Object System.Text.UTF8Encoding($false, $true)
        try { return $utf8.GetString($bytes) } catch { }
        return [System.Text.Encoding]::GetEncoding(936).GetString($bytes)
    } catch { return "" }
}

function Start-ChildProcess([string]$exe, [string]$argStr, [switch]$Elevate, [string]$ExplicitLog) {
    $script:timer.Enabled = $false
    if ($ExplicitLog) {
        $script:outLog = $ExplicitLog
        $script:errLog = $null
        if (Test-Path $ExplicitLog) { Remove-Item $ExplicitLog -Force -ErrorAction SilentlyContinue }
    } else {
        $script:outLog = Join-Path $env:TEMP ("nexpe_o_{0}.log" -f ([guid]::NewGuid().ToString("N")))
        $script:errLog = Join-Path $env:TEMP ("nexpe_e_{0}.log" -f ([guid]::NewGuid().ToString("N")))
    }
    $script:lastLogText = ""
    $script:txtLog.Clear()
    $env:PYTHONIOENCODING = "utf-8"
    $env:PYTHONHOME = ""
    $env:PYTHONPATH = ""
    $env:PYTHONNOUSERSITE = "1"
    try {
        if ($Elevate) {
            $script:proc = Start-Process -FilePath $exe -ArgumentList $argStr -Verb RunAs -PassThru
        } else {
            $script:proc = Start-Process -FilePath $exe -ArgumentList $argStr -RedirectStandardOutput $script:outLog -RedirectStandardError $script:errLog -PassThru -WindowStyle Hidden
        }
    } catch {
        Add-Log ("启动失败：" + $_.Exception.Message)
        Set-Status "启动失败" "Red"
        $script:proc = $null
        return $false
    }
    $script:timer.Enabled = $true
    return $true
}

function Set-Busy([bool]$busy) {
    $script:btnBuild.Enabled      = -not $busy
    $script:btnVerify.Enabled     = -not $busy
    $script:btnWrite.Enabled      = -not $busy
    $script:btnImportFile.Enabled = -not $busy
    $script:btnImportDir.Enabled  = -not $busy
    $script:btnDrvFile.Enabled    = -not $busy
    $script:btnDrvDir.Enabled     = -not $busy
}

# ---------------------------------------------------------------- 窗体
$form = New-Object System.Windows.Forms.Form
$form.Text = "NexPE 工具箱"
$form.Size = New-Object System.Drawing.Size(980, 780)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedSingle"
$form.MaximizeBox = $false
$form.StartPosition = "Manual"
try {
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $posX = [int](($wa.Width - $form.Width) / 2) + $wa.X
    $posY = [int](($wa.Height - $form.Height) / 2) + $wa.Y
    if ($posX -lt 0) { $posX = 40 }
    if ($posY -lt 0) { $posY = 40 }
    if (($posX + $form.Width) -gt $wa.Width) { $posX = [math]::Max(0, $wa.Width - $form.Width) }
    if (($posY + $form.Height) -gt $wa.Height) { $posY = [math]::Max(0, $wa.Height - $form.Height) }
    $form.Location = New-Object System.Drawing.Point($posX, $posY)
} catch {
    $form.Location = New-Object System.Drawing.Point(40, 40)
}
$form.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
$form.BackColor = [System.Drawing.Color]::FromArgb(245, 246, 248)

$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Location = New-Object System.Drawing.Point(12, 10)
$tabs.Size = New-Object System.Drawing.Size(946, 420)
$form.Controls.Add($tabs)

# ---------------- Tab1 编译
$tabBuild = New-Object System.Windows.Forms.TabPage
$tabBuild.Text = "  编译 ISO  "
$tabBuild.BackColor = [System.Drawing.Color]::White
$tabs.TabPages.Add($tabBuild)

$l1 = New-Object System.Windows.Forms.Label
$l1.Text = "选择来源"; $l1.Location = New-Object System.Drawing.Point(18, 16); $l1.AutoSize = $true
$l1.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 10, [System.Drawing.FontStyle]::Bold)
$tabBuild.Controls.Add($l1)

$script:rbIso = New-Object System.Windows.Forms.RadioButton
$script:rbIso.Text = "官方 ISO 镜像（默认列出 iso 文件夹里的镜像）"
$script:rbIso.Location = New-Object System.Drawing.Point(20, 48); $script:rbIso.AutoSize = $true
$script:rbIso.Checked = $true
$tabBuild.Controls.Add($script:rbIso)

$script:cbIso = New-Object System.Windows.Forms.ComboBox
$script:cbIso.Location = New-Object System.Drawing.Point(42, 76)
$script:cbIso.Size = New-Object System.Drawing.Size(760, 26)
$script:cbIso.DropDownStyle = "DropDown"
$tabBuild.Controls.Add($script:cbIso)

$btnBrowseIso = New-Object System.Windows.Forms.Button
$btnBrowseIso.Text = "浏览…"; $btnBrowseIso.Location = New-Object System.Drawing.Point(812, 74)
$btnBrowseIso.Size = New-Object System.Drawing.Size(100, 28)
$tabBuild.Controls.Add($btnBrowseIso)

$script:rbDir = New-Object System.Windows.Forms.RadioButton
$script:rbDir.Text = "内置 iso_root 目录（已展开的 PE 文件树）"
$script:rbDir.Location = New-Object System.Drawing.Point(20, 116); $script:rbDir.AutoSize = $true
$tabBuild.Controls.Add($script:rbDir)

$script:tbDir = New-Object System.Windows.Forms.TextBox
$script:tbDir.Location = New-Object System.Drawing.Point(42, 144)
$script:tbDir.Size = New-Object System.Drawing.Size(760, 26)
$script:tbDir.Text = $script:ISOROOT
$tabBuild.Controls.Add($script:tbDir)

$btnBrowseDir = New-Object System.Windows.Forms.Button
$btnBrowseDir.Text = "选择…"; $btnBrowseDir.Location = New-Object System.Drawing.Point(812, 142)
$btnBrowseDir.Size = New-Object System.Drawing.Size(100, 28)
$tabBuild.Controls.Add($btnBrowseDir)

$l2 = New-Object System.Windows.Forms.Label
$l2.Text = "输出位置"; $l2.Location = New-Object System.Drawing.Point(18, 186); $l2.AutoSize = $true
$l2.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 10, [System.Drawing.FontStyle]::Bold)
$tabBuild.Controls.Add($l2)

$script:tbOut = New-Object System.Windows.Forms.TextBox
$script:tbOut.Location = New-Object System.Drawing.Point(20, 214)
$script:tbOut.Size = New-Object System.Drawing.Size(782, 26)
$script:tbOut.Text = $script:OUTDIR
$script:tbOut.ReadOnly = $true
$tabBuild.Controls.Add($script:tbOut)

$btnBrowseOut = New-Object System.Windows.Forms.Button
$btnBrowseOut.Text = "选择…"; $btnBrowseOut.Location = New-Object System.Drawing.Point(812, 212)
$btnBrowseOut.Size = New-Object System.Drawing.Size(100, 28)
$tabBuild.Controls.Add($btnBrowseOut)

$script:lblOutName = New-Object System.Windows.Forms.Label
$script:lblOutName.Text = ""
$script:lblOutName.Location = New-Object System.Drawing.Point(22, 248)
$script:lblOutName.AutoSize = $true
$script:lblOutName.ForeColor = [System.Drawing.Color]::FromArgb(80, 90, 110)
$tabBuild.Controls.Add($script:lblOutName)

$script:btnBuild = New-Object System.Windows.Forms.Button
$script:btnBuild.Text = "开始编译"
$script:btnBuild.Location = New-Object System.Drawing.Point(20, 280)
$script:btnBuild.Size = New-Object System.Drawing.Size(180, 42)
$script:btnBuild.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
$script:btnBuild.ForeColor = [System.Drawing.Color]::White
$script:btnBuild.FlatStyle = "Flat"
$script:btnBuild.FlatAppearance.BorderSize = 0
$tabBuild.Controls.Add($script:btnBuild)

$lHint = New-Object System.Windows.Forms.Label
$lHint.Text = "编译自动叠加 dist\FirPE 自定义目录；输出文件名自动为 NexPE_日期.iso"
$lHint.Location = New-Object System.Drawing.Point(214, 292)
$lHint.AutoSize = $true
$lHint.ForeColor = [System.Drawing.Color]::FromArgb(110, 115, 125)
$tabBuild.Controls.Add($lHint)

# ---------------- Tab2 校验
$tabVerify = New-Object System.Windows.Forms.TabPage
$tabVerify.Text = "  校验 ISO  "
$tabVerify.BackColor = [System.Drawing.Color]::White
$tabs.TabPages.Add($tabVerify)

$lv1 = New-Object System.Windows.Forms.Label
$lv1.Text = "要校验的 ISO"; $lv1.Location = New-Object System.Drawing.Point(18, 20); $lv1.AutoSize = $true
$tabVerify.Controls.Add($lv1)

$script:tbVerifyIso = New-Object System.Windows.Forms.TextBox
$script:tbVerifyIso.Location = New-Object System.Drawing.Point(20, 46)
$script:tbVerifyIso.Size = New-Object System.Drawing.Size(760, 26)
$tabVerify.Controls.Add($script:tbVerifyIso)

$btnBrowseVIso = New-Object System.Windows.Forms.Button
$btnBrowseVIso.Text = "浏览…"; $btnBrowseVIso.Location = New-Object System.Drawing.Point(792, 44)
$btnBrowseVIso.Size = New-Object System.Drawing.Size(100, 28)
$tabVerify.Controls.Add($btnBrowseVIso)

$lv2 = New-Object System.Windows.Forms.Label
$lv2.Text = "比对源（可选：目录或 .iso，留空只校验镜像结构）"; $lv2.Location = New-Object System.Drawing.Point(18, 86); $lv2.AutoSize = $true
$tabVerify.Controls.Add($lv2)

$script:tbVerifySrc = New-Object System.Windows.Forms.TextBox
$script:tbVerifySrc.Location = New-Object System.Drawing.Point(20, 112)
$script:tbVerifySrc.Size = New-Object System.Drawing.Size(600, 26)
$tabVerify.Controls.Add($script:tbVerifySrc)

$btnBrowseVSrcIso = New-Object System.Windows.Forms.Button
$btnBrowseVSrcIso.Text = "选 ISO…"; $btnBrowseVSrcIso.Location = New-Object System.Drawing.Point(632, 110)
$btnBrowseVSrcIso.Size = New-Object System.Drawing.Size(120, 28)
$tabVerify.Controls.Add($btnBrowseVSrcIso)

$btnBrowseVSrc = New-Object System.Windows.Forms.Button
$btnBrowseVSrc.Text = "选目录…"; $btnBrowseVSrc.Location = New-Object System.Drawing.Point(764, 110)
$btnBrowseVSrc.Size = New-Object System.Drawing.Size(128, 28)
$tabVerify.Controls.Add($btnBrowseVSrc)

$script:btnVerify = New-Object System.Windows.Forms.Button
$script:btnVerify.Text = "开始校验"
$script:btnVerify.Location = New-Object System.Drawing.Point(20, 160)
$script:btnVerify.Size = New-Object System.Drawing.Size(180, 42)
$script:btnVerify.BackColor = [System.Drawing.Color]::FromArgb(16, 137, 62)
$script:btnVerify.ForeColor = [System.Drawing.Color]::White
$script:btnVerify.FlatStyle = "Flat"
$script:btnVerify.FlatAppearance.BorderSize = 0
$tabVerify.Controls.Add($script:btnVerify)

$lvh = New-Object System.Windows.Forms.Label
$lvh.Text = "校验卷标、Joliet/UDF、根目录关键文件、El Torito 双启动条目"
$lvh.Location = New-Object System.Drawing.Point(214, 172); $lvh.AutoSize = $true
$lvh.ForeColor = [System.Drawing.Color]::FromArgb(110, 115, 125)
$tabVerify.Controls.Add($lvh)

# ---------------- Tab3 导入
$tabImport = New-Object System.Windows.Forms.TabPage
$tabImport.Text = "  工具与驱动  "
$tabImport.BackColor = [System.Drawing.Color]::White
$tabs.TabPages.Add($tabImport)

$gi = New-Object System.Windows.Forms.GroupBox
$gi.Text = "导入工具（放到 dist\FirPE\Tools，重新编译后生效）"
$gi.Location = New-Object System.Drawing.Point(18, 18)
$gi.Size = New-Object System.Drawing.Size(900, 130)
$tabImport.Controls.Add($gi)

$li1 = New-Object System.Windows.Forms.Label
$li1.Text = "支持任意文件；导入后由 FirPE\Tools\Tools.toml 决定是否显示在开始菜单。"
$li1.Location = New-Object System.Drawing.Point(16, 30); $li1.AutoSize = $true
$li1.ForeColor = [System.Drawing.Color]::FromArgb(110, 115, 125)
$gi.Controls.Add($li1)

$script:btnImportFile = New-Object System.Windows.Forms.Button
$script:btnImportFile.Text = "导入文件…"
$script:btnImportFile.Location = New-Object System.Drawing.Point(16, 62)
$script:btnImportFile.Size = New-Object System.Drawing.Size(140, 34)
$gi.Controls.Add($script:btnImportFile)

$script:btnImportDir = New-Object System.Windows.Forms.Button
$script:btnImportDir.Text = "导入文件夹…"
$script:btnImportDir.Location = New-Object System.Drawing.Point(168, 62)
$script:btnImportDir.Size = New-Object System.Drawing.Size(140, 34)
$gi.Controls.Add($script:btnImportDir)

$gd = New-Object System.Windows.Forms.GroupBox
$gd.Text = "导入驱动（放到 dist\boot\drivers，PE 启动时自动加载）"
$gd.Location = New-Object System.Drawing.Point(18, 164)
$gd.Size = New-Object System.Drawing.Size(900, 130)
$tabImport.Controls.Add($gd)

$ld1 = New-Object System.Windows.Forms.Label
$ld1.Text = "建议放 7z 压缩的驱动包；同时同步到 iso_root\boot\drivers，两种编译方式都能带上。"
$ld1.Location = New-Object System.Drawing.Point(16, 30); $ld1.AutoSize = $true
$ld1.ForeColor = [System.Drawing.Color]::FromArgb(110, 115, 125)
$gd.Controls.Add($ld1)

$script:btnDrvFile = New-Object System.Windows.Forms.Button
$script:btnDrvFile.Text = "导入文件…"
$script:btnDrvFile.Location = New-Object System.Drawing.Point(16, 62)
$script:btnDrvFile.Size = New-Object System.Drawing.Size(140, 34)
$gd.Controls.Add($script:btnDrvFile)

$script:btnDrvDir = New-Object System.Windows.Forms.Button
$script:btnDrvDir.Text = "导入文件夹…"
$script:btnDrvDir.Location = New-Object System.Drawing.Point(168, 62)
$script:btnDrvDir.Size = New-Object System.Drawing.Size(140, 34)
$gd.Controls.Add($script:btnDrvDir)

# ---------------- Tab4 写盘
$tabWrite = New-Object System.Windows.Forms.TabPage
$tabWrite.Text = "  写入 U 盘  "
$tabWrite.BackColor = [System.Drawing.Color]::White
$tabs.TabPages.Add($tabWrite)

$lw1 = New-Object System.Windows.Forms.Label
$lw1.Text = "要写入的 ISO"; $lw1.Location = New-Object System.Drawing.Point(18, 20); $lw1.AutoSize = $true
$tabWrite.Controls.Add($lw1)

$script:tbWriteIso = New-Object System.Windows.Forms.TextBox
$script:tbWriteIso.Location = New-Object System.Drawing.Point(20, 46)
$script:tbWriteIso.Size = New-Object System.Drawing.Size(760, 26)
$tabWrite.Controls.Add($script:tbWriteIso)

$btnBrowseWIso = New-Object System.Windows.Forms.Button
$btnBrowseWIso.Text = "浏览…"; $btnBrowseWIso.Location = New-Object System.Drawing.Point(792, 44)
$btnBrowseWIso.Size = New-Object System.Drawing.Size(100, 28)
$tabWrite.Controls.Add($btnBrowseWIso)

$lw2 = New-Object System.Windows.Forms.Label
$lw2.Text = "目标 U 盘"; $lw2.Location = New-Object System.Drawing.Point(18, 86); $lw2.AutoSize = $true
$tabWrite.Controls.Add($lw2)

$script:cbDisk = New-Object System.Windows.Forms.ComboBox
$script:cbDisk.Location = New-Object System.Drawing.Point(20, 112)
$script:cbDisk.Size = New-Object System.Drawing.Size(760, 26)
$script:cbDisk.DropDownStyle = "DropDownList"
$tabWrite.Controls.Add($script:cbDisk)

$btnRefreshDisk = New-Object System.Windows.Forms.Button
$btnRefreshDisk.Text = "刷新"; $btnRefreshDisk.Location = New-Object System.Drawing.Point(792, 110)
$btnRefreshDisk.Size = New-Object System.Drawing.Size(100, 28)
$tabWrite.Controls.Add($btnRefreshDisk)

$script:chkConfirm = New-Object System.Windows.Forms.CheckBox
$script:chkConfirm.Text = "我确认：写入会清空该 U 盘上的全部数据"
$script:chkConfirm.Location = New-Object System.Drawing.Point(20, 152)
$script:chkConfirm.AutoSize = $true
$script:chkConfirm.ForeColor = [System.Drawing.Color]::FromArgb(170, 40, 40)
$tabWrite.Controls.Add($script:chkConfirm)

$script:btnWrite = New-Object System.Windows.Forms.Button
$script:btnWrite.Text = "开始写盘"
$script:btnWrite.Location = New-Object System.Drawing.Point(20, 186)
$script:btnWrite.Size = New-Object System.Drawing.Size(180, 42)
$script:btnWrite.BackColor = [System.Drawing.Color]::FromArgb(196, 62, 52)
$script:btnWrite.ForeColor = [System.Drawing.Color]::White
$script:btnWrite.FlatStyle = "Flat"
$script:btnWrite.FlatAppearance.BorderSize = 0
$tabWrite.Controls.Add($script:btnWrite)

$lwh = New-Object System.Windows.Forms.Label
$lwh.Text = "会请求管理员权限：清空磁盘 → MBR → 活动 FAT32 分区（卷标 FIRPE）→ 复制文件 → 校验"
$lwh.Location = New-Object System.Drawing.Point(214, 198); $lwh.AutoSize = $true
$lwh.ForeColor = [System.Drawing.Color]::FromArgb(110, 115, 125)
$tabWrite.Controls.Add($lwh)

# ---------------- 日志区
$gbLog = New-Object System.Windows.Forms.GroupBox
$gbLog.Text = "运行日志"
$gbLog.Location = New-Object System.Drawing.Point(12, 440)
$gbLog.Size = New-Object System.Drawing.Size(946, 250)
$form.Controls.Add($gbLog)

$script:txtLog = New-Object System.Windows.Forms.TextBox
$script:txtLog.Location = New-Object System.Drawing.Point(10, 22)
$script:txtLog.Size = New-Object System.Drawing.Size(926, 218)
$script:txtLog.Multiline = $true
$script:txtLog.ReadOnly = $true
$script:txtLog.ScrollBars = "Vertical"
$script:txtLog.BackColor = [System.Drawing.Color]::FromArgb(30, 32, 36)
$script:txtLog.ForeColor = [System.Drawing.Color]::FromArgb(210, 215, 220)
$script:txtLog.Font = New-Object System.Drawing.Font("Consolas", 9)
$gbLog.Controls.Add($script:txtLog)

$script:lblStatus = New-Object System.Windows.Forms.Label
$script:lblStatus.Text = "就绪"
$script:lblStatus.Location = New-Object System.Drawing.Point(14, 700)
$script:lblStatus.AutoSize = $true
$form.Controls.Add($script:lblStatus)

# ---------------- 定时器
$script:timer = New-Object System.Windows.Forms.Timer
$script:timer.Interval = 700
$script:timer.Add_Tick({
    if (-not $script:proc) { $script:timer.Enabled = $false; return }
    $text = ""
    foreach ($f in @($script:outLog, $script:errLog)) {
        if ($f -and (Test-Path $f)) { $text += (Read-LogFile $f) }
    }
    if ($text -ne $script:lastLogText) {
        $script:lastLogText = $text
        $script:txtLog.Text = $text.TrimEnd()
        $script:txtLog.SelectionStart = $script:txtLog.TextLength
        $script:txtLog.ScrollToCaret()
    }
    $exited = $false
    try { $exited = $script:proc.HasExited } catch { $exited = $true }
    if ($exited) {
        $script:timer.Enabled = $false
        $code = -1
        try { $code = $script:proc.ExitCode } catch { }
        $script:proc = $null
        Set-Busy $false
        $t = $script:lastLogText
        if ($script:currentAction -eq "build") {
            if (($code -eq 0) -or ($t -match "整体\s*:\s*通过")) { Set-Status "编译完成" "Green"; Add-Log ">>> 编译成功" }
            else { Set-Status "编译结束，请查看日志" "DarkOrange"; Add-Log (">>> 编译结束，退出码 " + $code) }
        } elseif ($script:currentAction -eq "verify") {
            if ($t -match "整体\s*:\s*通过") { Set-Status "校验通过" "Green"; Add-Log ">>> 校验通过" }
            else { Set-Status "校验未通过" "Red"; Add-Log ">>> 校验未通过" }
        } elseif ($script:currentAction -eq "write") {
            if ($t -match "RESULT: OK") { Set-Status "写盘完成" "Green"; Add-Log ">>> 写盘完成" }
            elseif ($t -match "RESULT: WARN") { Set-Status "写盘完成但有警告" "DarkOrange" }
            else { Set-Status "写盘失败" "Red"; Add-Log ">>> 写盘失败，请查看日志" }
        }
        $script:currentAction = ""
    }
})

# ---------------- 事件：浏览
$btnBrowseIso.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "选择 ISO 镜像"
    $dlg.Filter = "ISO 镜像|*.iso|所有文件|*.*"
    if (Test-Path $script:ISO_DIR) { $dlg.InitialDirectory = $script:ISO_DIR }
    if ($dlg.ShowDialog() -eq "OK") { $script:cbIso.Text = $dlg.FileName }
})

$btnBrowseDir.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "选择已展开的 PE 文件树目录（需包含 bootmgr）"
    $dlg.SelectedPath = $script:tbDir.Text
    if ($dlg.ShowDialog() -eq "OK") { $script:tbDir.Text = $dlg.SelectedPath }
})

$btnBrowseOut.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "选择输出文件夹"
    $dlg.SelectedPath = $script:tbOut.Text
    if ($dlg.ShowDialog() -eq "OK") {
        $script:tbOut.Text = $dlg.SelectedPath
        $script:lblOutName.Text = "将生成：" + (Get-OutputIsoPath)
    }
})

$btnBrowseVIso.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "选择要校验的 ISO"
    $dlg.Filter = "ISO 镜像|*.iso|所有文件|*.*"
    if ($dlg.ShowDialog() -eq "OK") { $script:tbVerifyIso.Text = $dlg.FileName }
})

$btnBrowseVSrc.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "选择比对源目录"
    if ($dlg.ShowDialog() -eq "OK") { $script:tbVerifySrc.Text = $dlg.SelectedPath }
})

$btnBrowseVSrcIso.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "选择比对源 ISO"
    $dlg.Filter = "ISO 镜像|*.iso|所有文件|*.*"
    if (Test-Path $script:ISO_DIR) { $dlg.InitialDirectory = $script:ISO_DIR }
    if ($dlg.ShowDialog() -eq "OK") { $script:tbVerifySrc.Text = $dlg.FileName }
})

$btnBrowseWIso.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "选择要写入 U 盘的 ISO"
    $dlg.Filter = "ISO 镜像|*.iso|所有文件|*.*"
    if (Test-Path $script:OUTDIR) { $dlg.InitialDirectory = $script:OUTDIR }
    if ($dlg.ShowDialog() -eq "OK") { $script:tbWriteIso.Text = $dlg.FileName }
})

$btnRefreshDisk.Add_Click({ Update-DiskList })

# ---------------- 事件：单选切换
$script:rbIso.Add_CheckedChanged({
    $on = $script:rbIso.Checked
    $script:cbIso.Enabled = $on
    $btnBrowseIso.Enabled = $on
    $script:tbDir.Enabled = -not $on
    $btnBrowseDir.Enabled = -not $on
})

# ---------------- 编译参数拼装（按钮与自检共用，保证测的就是实际跑的）
function Get-BuildArgs {
    $res = [pscustomobject]@{ Ok = $false; Arg = ""; Out = "" }
    if ($script:proc) { Add-Log "已有任务在运行，请等待完成"; return $res }
    if (-not (Test-Path -LiteralPath $script:PY))   { Add-Log ("缺少 python 运行时，期望路径：" + $script:PY); Add-Log "请确认 tools\python\python.exe 存在"; return $res }
    if (-not (Test-Path -LiteralPath $script:MAKE)) { Add-Log ("缺少 make_iso.py，期望路径：" + $script:MAKE); return $res }

    $outPath = $script:tbOut.Text.Trim()
    if (-not $outPath) { $outPath = $script:OUTDIR; $script:tbOut.Text = $outPath }
    if (-not (Test-Path $outPath)) {
        try { New-Item -ItemType Directory -Force -Path $outPath | Out-Null }
        catch { Add-Log ("无法创建输出目录：" + $outPath); return $res }
    }
    $outFile = Get-OutputIsoPath
    $script:lblOutName.Text = "将生成：" + $outFile

    $extra = ""
    $distFirpe = Join-Path $script:DIST "FirPE"
    if (Test-Path (Join-Path $distFirpe "config.ini")) { $extra = "--extra-dir `"$distFirpe`"" }

    if ($script:rbIso.Checked) {
        $isoSeed = $script:cbIso.Text.Trim()
        if ((-not $isoSeed) -or (-not (Test-Path -LiteralPath $isoSeed))) { Add-Log "请选择一个有效的 ISO 文件"; return $res }
        $argStr = "-E -s -u `"$($script:MAKE)`" --src-iso `"$isoSeed`" $extra --out `"$outFile`" --label FIRPE_MOD"
        Add-Log ("来源：ISO 镜像 " + $isoSeed)
    } else {
        $dirSeed = $script:tbDir.Text.Trim()
        if (-not $dirSeed) { Add-Log "请选择 iso_root 目录"; return $res }
        $dirSeed = $dirSeed.TrimEnd("\")
        if (-not (Test-Path (Join-Path $dirSeed "bootmgr"))) { Add-Log "该目录下没有 bootmgr，不是有效的 PE 文件树"; return $res }
        $argStr = "-E -s -u `"$($script:MAKE)`" --src `"$dirSeed`" --out `"$outFile`" --label FIRPE_MOD"
        Add-Log ("来源：目录 " + $dirSeed)
    }

    $res.Ok = $true
    $res.Arg = $argStr
    $res.Out = $outFile
    return $res
}

# ---------------- 事件：编译
$script:btnBuild.Add_Click({
    $r = Get-BuildArgs
    if (-not $r.Ok) { return }
    $script:currentAction = "build"
    Set-Busy $true
    Set-Status "编译中 ..." "Blue"
    if (-not (Start-ChildProcess $script:PY $r.Arg)) { Set-Busy $false }
    else {
        Add-Log "开始编译，请稍候 ..."
        Add-Log ("输出：" + $r.Out)
        $script:tbVerifyIso.Text = $r.Out
        $script:tbWriteIso.Text = $r.Out
    }
})

# ---------------- 事件：校验
$script:btnVerify.Add_Click({
    if ($script:proc) { Add-Log "已有任务在运行，请等待完成"; return }
    $iso = $script:tbVerifyIso.Text.Trim()
    if ((-not $iso) -or (-not (Test-Path -LiteralPath $iso))) { Add-Log "请选择一个有效的 ISO 文件"; return }
    $src = $script:tbVerifySrc.Text.Trim()
    $arg = "-E -s -u `"$($script:VERIFY)`" `"$iso`""
    if ($src) { $arg += " `"$src`"" }
    $script:currentAction = "verify"
    Set-Busy $true
    Set-Status "校验中 ..." "Blue"
    if (-not (Start-ChildProcess $script:PY $arg)) { Set-Busy $false }
    else { Add-Log ("校验：" + $iso) }
})

# ---------------- 事件：导入
function Import-ToDir([string[]]$files, [string]$target, [string]$label) {
    if (-not (Test-Path $target)) { New-Item -ItemType Directory -Force -Path $target | Out-Null }
    $n = 0
    foreach ($f in $files) {
        try {
            Copy-Item -LiteralPath $f -Destination $target -Recurse -Force
            Add-Log ("导入" + $label + "：" + (Split-Path $f -Leaf))
            $n++
        } catch {
            Add-Log ("导入失败 " + (Split-Path $f -Leaf) + "：" + $_.Exception.Message)
        }
    }
    Add-Log ("共导入 " + $n + " 项到 " + $target)
}

$script:btnImportFile.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "选择要导入的工具（可多选）"
    $dlg.Multiselect = $true
    $dlg.Filter = "所有文件|*.*"
    if ($dlg.ShowDialog() -ne "OK") { return }
    Import-ToDir $dlg.FileNames (Join-Path $script:DIST "FirPE\Tools") "工具"
    Add-Log "重新编译 ISO 后生效"
})

$script:btnImportDir.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "选择要导入的工具文件夹"
    if ($dlg.ShowDialog() -ne "OK") { return }
    Import-ToDir @($dlg.SelectedPath) (Join-Path $script:DIST "FirPE\Tools") "工具"
    Add-Log "重新编译 ISO 后生效"
})

$script:btnDrvFile.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "选择要导入的驱动（可多选，建议 .7z）"
    $dlg.Multiselect = $true
    $dlg.Filter = "驱动包|*.7z;*.zip;*.cab|所有文件|*.*"
    if ($dlg.ShowDialog() -ne "OK") { return }
    Import-ToDir $dlg.FileNames (Join-Path $script:DIST "boot\drivers") "驱动"
    Import-ToDir $dlg.FileNames (Join-Path $script:ISOROOT "boot\drivers") "驱动"
    Add-Log "重新编译 ISO 后生效"
})

$script:btnDrvDir.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "选择要导入的驱动文件夹"
    if ($dlg.ShowDialog() -ne "OK") { return }
    Import-ToDir @($dlg.SelectedPath) (Join-Path $script:DIST "boot\drivers") "驱动"
    Import-ToDir @($dlg.SelectedPath) (Join-Path $script:ISOROOT "boot\drivers") "驱动"
    Add-Log "重新编译 ISO 后生效"
})

# ---------------- 事件：写盘
$script:btnWrite.Add_Click({
    if ($script:proc) { Add-Log "已有任务在运行，请等待完成"; return }
    $iso = $script:tbWriteIso.Text.Trim()
    if ((-not $iso) -or (-not (Test-Path -LiteralPath $iso))) { Add-Log "请选择要写入的 ISO 文件"; return }
    $sel = $script:cbDisk.Text
    if ((-not $sel) -or (-not $script:diskMap.ContainsKey($sel))) { Add-Log "请选择目标 U 盘（可点刷新）"; return }
    if (-not $script:chkConfirm.Checked) {
        [void][System.Windows.Forms.MessageBox]::Show("请先勾选「我确认会清空该 U 盘上的全部数据」。", "提示")
        return
    }
    $num = $script:diskMap[$sel]
    $r = [System.Windows.Forms.MessageBox]::Show(
        ("即将清空 Disk {0} 的全部数据，并写入：`r`n{1}`r`n`r`n确定继续？" -f $num, $iso),
        "确认写盘", "YesNo", "Warning")
    if ($r -ne "Yes") { return }

    $log = Join-Path $env:TEMP ("nexpe_write_{0}.log" -f ([guid]::NewGuid().ToString("N")))
    $argStr = "-NoProfile -ExecutionPolicy Bypass -File `"$($script:WRITE)`" -IsoPath `"$iso`" -DiskNumber $num -LogFile `"$log`""
    $script:currentAction = "write"
    Set-Busy $true
    Set-Status "等待管理员授权 ..." "Blue"
    if (-not (Start-ChildProcess "powershell.exe" $argStr -Elevate -ExplicitLog $log)) { Set-Busy $false; return }
    Add-Log "已请求管理员权限，请在 UAC 窗口点「是」"
})

# ---------------- 初始化
Update-IsoList
Update-DiskList
$script:lblOutName.Text = "将生成：" + (Get-OutputIsoPath)
$script:lblStatus.Text = "就绪"

if ($SelfTest) {
    Write-Output ("UI 构建成功：控件数 " + $form.Controls.Count)
    Write-Output ("ROOT   = " + $script:ROOT)
    Write-Output ("PY     = " + $script:PY   + "   存在=" + (Test-Path -LiteralPath $script:PY))
    Write-Output ("MAKE   = " + $script:MAKE + "   存在=" + (Test-Path -LiteralPath $script:MAKE))
    Write-Output ("VERIFY = " + $script:VERIFY + "   存在=" + (Test-Path -LiteralPath $script:VERIFY))
    Write-Output ("WRITE  = " + $script:WRITE + "   存在=" + (Test-Path -LiteralPath $script:WRITE))
    Write-Output ("OUTDIR = " + $script:OUTDIR)
    try {
        $rb = Get-BuildArgs
        Write-Output ("BUILD  OK=" + $rb.Ok)
        Write-Output ("ARGS   = " + $rb.Arg)
        Write-Output ("OUTISO = " + $rb.Out)
    } catch {
        Write-Output ("BUILD  测试异常: " + $_.Exception.Message)
    }
    exit 0
}

if ($Shot) {
    $form.Show()
    [System.Windows.Forms.Application]::DoEvents()
    Start-Sleep -Milliseconds 600
    [System.Windows.Forms.Application]::DoEvents()
    $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
    $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
    $bmp.Save($Shot, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Output ("SHOT " + $Shot)
    $form.Close()
    exit 0
}

[void]$form.ShowDialog()
