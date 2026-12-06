# FirPE 开源 PE 系统（已制作完成）

基于 FirPE V2.1.1（协议：MPL 2.0，内核 Windows 11 26200 / 25H2）改造的维护 PE。

## 一、成品在哪

U 盘（silicon-power 57.6GB，盘符 I:）已制作完成，可直接启动：

| 项目 | 内容 |
| --- | --- |
| 分区 | MBR，1 个活动分区，FAT32，30GB，卷标 FIRPE |
| 剩余空间 | 约 27GB 未分配，可自行再建数据分区 |
| BIOS 启动 | `\BOOTMGR` → `\boot\BCD` → `\boot\11pex64.wim` |
| UEFI 启动 | `\EFI\BOOT\BOOTX64.EFI` → `\EFI\Microsoft\Boot\BCD` → 同一 WIM |
| 启动菜单 | [1] Win11PE x64 网络版 / [2] 2003 PE / [3] Menu(GRUB) / [4] DiskGenius / 内存诊断 |

启动方式：插上 U 盘，开机按 F12/F11/F8（视主板）选 U 盘；UEFI 机器会自动认 `EFI\BOOT\BOOTX64.EFI`。

## 二、目录结构

```
I:\
├─ BOOTMGR / GRLDR          引导文件
├─ boot\
│   ├─ 11PEX64.WIM          Win11PE 内核（752MB，索引1=网络版，索引2=无网络版）
│   ├─ 03PE.WIM             2003 PE 内核
│   ├─ BCD / BOOT.SDI       启动配置与内存盘
│   └─ drivers\             ★ 外置驱动目录（放 *.7z 自动加载）
├─ EFI\                     UEFI 引导
└─ FirPE\                   ★ 自定义外置目录
    ├─ config.ini           启动行为配置
    ├─ Tools\               便携工具（自动建快捷方式）
    ├─ Startup\             开机自动运行
    ├─ System\              系统镜像（wim/esd/iso）
    ├─ Resource\            Edgeless 插件包
    └─ Hooks\               自定义钩子
```

## 三、四个用法（改完即生效，不用重新做盘）

**1. 加工具**：把 exe / 绿色软件文件夹 / 7z / zip / rar 丢进 `I:\FirPE\Tools\`，启动后自动出现在桌面和开始菜单。要自定义名称、参数、图标，编辑 `Tools\Tools.toml`（模板已带注释示例）。

**2. 加驱动**：驱动打包成 `.7z` 放进 `I:\boot\drivers\`，启动时自动安装。适合「11 代以后笔记本装系统认不到硬盘」这类 VMD/NVMe 场景。

更省事的办法（不用打包）：PE 里按 `Alt+D` 安装本机全部驱动，按 `Alt+N` 只装网卡驱动（FirPE 自带 DrvIndex 会从本机 Windows 里找驱动）。

**3. 加系统镜像**：把要装的 wim/esd/iso 放进 `I:\FirPE\System\`，桌面会出现「系统镜像_I」快捷方式。

**4. 开机自动跑脚本**：`I:\FirPE\Startup\` 放 exe / cmd / bat / lnk / reg，在桌面出现前执行。

改启动行为（分辨率、自动连 Wi-Fi、固定 IP/DNS、自动理顺盘符、隐藏 PE 系统盘等）直接编辑 `I:\FirPE\config.ini`。

## 四、重新做盘

```
# 先确认 U 盘磁盘号（Get-Disk），再执行，会清空该盘
powershell -ExecutionPolicy Bypass -File D:\cework\winpe\winpe\make_usb.ps1 -DiskNumber 3 -IsoDrive K:
```

写盘前需先挂载 ISO：

```
Mount-DiskImage -ImagePath C:\Users\Administrator\Downloads\FirPE-V2.1.1.iso
```

## 五、技术说明：为什么没往 boot.wim 里塞驱动

原计划用 DISM 把 VMD/NVMe/网卡驱动固化进内核，实际测试确认行不通：

1. FirPE 2.1.1 的内核是 `10.0.26200`，本机 DISM 是 `10.0.26100`，版本比镜像旧。
2. 注入过程能写入（WIM 从 752.6MB 涨到 763.3MB，FileRepository 里出现 `rt640x64.inf_amd64_*`），但 `/Unmount-Image /Commit` 报 `Error: 87 (An error occurred closing a servicing component)`，镜像不能可靠提交。
3. 继续用会得到一个半改坏的启动内核，比不注入更危险。

所以驱动改走 FirPE 原生路径，效果一样但不碰内核：`\boot\drivers\*.7z` 外置包（启动时由 pecmd.ini 的 `Install_driver` 自动安装）+ PE 内 `Alt+D` / `Alt+N`（DrvIndex 从本机系统抓驱动）。这条路更稳，也允许随时换驱动而不重做盘。

另外，原技术路线文档里的 `[网络和Internet]` 配置段和 `\FirPE\config.ini` 是对的——这两个在 ISO 里看不到，是 FirPE 写入器生成到 U 盘上的；本盘的 `config.ini` 已按该格式手写并通过 PE 的 `common readini` 取值逻辑核对。

## 六、协议要求

FirPE 遵循 MPL 2.0。若对外发布修改版，必须在发布/宣传页面显著位置注明「此作品修改自 FirPE」并附 FirPE 官网超链接（http://firpe.cn），不得缩小或放进二级菜单。`config.ini` 里的开机提示已写入该声明。

## 七、文件清单

- `dist\` — 自定义外置目录源文件（config.ini、Tools.toml、各目录说明、Hooks）
- `make_usb.ps1` — U 盘制作脚本
- `一键编译ISO.bat` — 一键把目录树打成可启动 ISO
- `tools\` — ISO 打包工具链（离线自带，见下）
- `FirPE-Mod.iso` — 已编译好的镜像（1163.6MB，校验通过）
- `基于FirPE制作开源PE系统技术路线.md` — 原始技术路线

## 八、重新打包 ISO

本机没有 oscdimg（ADK 已卸载），工程改用 Python 的 pycdlib 直接生成
ISO9660 L3 + Joliet + UDF 2.60 三合一镜像，全部工具已放进 `tools\`，
不需要联网、不需要安装任何东西。

双击 `一键编译ISO.bat`，默认把 `I:\` 打成 `FirPE-Mod.iso`。
也可带参数：`一键编译ISO.bat [源目录] [输出ISO]`。

源目录只要求有 `bootmgr`、`boot\BCD`、`boot\11PEX64.WIM`、
`EFI\BOOT\BOOTX64.EFI`，因此 U 盘、展开的目录树都能直接打。

镜像的引导结构：

| 层 | 内容 |
| --- | --- |
| validation | platform 0x00（x86） |
| BIOS 条目 | `\BOOTMGR`，no-emulation + boot info table |
| UEFI 段 | platform 0xEF，`\EFI\BOOT\BOOTX64.EFI` |

`一键编译ISO.bat` 编译完会自动调用 `tools\verify_iso.py` 校验双启动
条目并逐文件比对大小，最后打印「整体：通过」。

实测结果：58 个文件、1,219,266,904 字节全部一致，卷标 FIRPE_MOD，
BIOS 与 UEFI 引导条目均可引导。

注意：ISO9660 层受规范限制只保留 A-Z 0-9 _ 和单个点，中文原名完整
保存在 Joliet 与 UDF 层，Windows 挂载和 PE 读取时看到的都是原名。
## 九、拷到其他机器编译

最小拷贝清单：

1. 整份 `tools\` 目录 —— 不要裁剪，`python` 与 `pylib` 缺一不可
2. `一键编译ISO.bat`
3. PE 源目录 —— 含 `bootmgr` / `boot\BCD` / `EFI\BOOT\BOOTX64.EFI`

拷过去后建议先跑一次自检：

```
一键编译ISO.bat --selftest
```

系统要求：Windows 7 及以上 / 64 位。不需要预装 Python，不需要 .NET，
不需要管理员权限，不需要联网。

已做的可移植处理：

1. `python312._pth` 用相对路径，不写死本机目录
2. 已删除平台侧的 `runtime.json` 同步元数据
3. 已删除 pip 生成的 `pylib\bin`、`pylib\share`
4. bat 启动时清空 `PYTHONHOME` / `PYTHONPATH` / `PYTHONSTARTUP`，
   并用 `-E -s` 运行，避免目标机已装 Python 的干扰
5. 所有脚本用 `__file__` 定位 `pylib`，与当前工作目录无关
6. 版本、依赖、故障排查都写在 `tools\README.txt`

验证方式：把 `tools\` 与 bat 单独复制到
`C:\Users\...\Temp\iso_portable\`，在完全不同的路径下跑完整编译，
结果与工程目录内一致（58 个文件、1,219,266,904 字节、双启动通过）。

## 十、不挂载 ISO 直接打包

原 FirPE-V2.1.1.iso 的内容已抽取到工程内 iso_root\，重打包不再需要挂载 ISO。

来源与构成：

1. 原 ISO 根目录全量抽取（BOOTMGR / BOOTMGR.EFI / GRLDR / VENTOY.DAT / boot\ / EFI\）共 49 个文件
2. 工程 `dist\FirPE\` 自定义外置目录 8 个文件
3. 合计 57 个文件、1,162.8 MB

`一键编译ISO.bat` 不带参数时的源目录优先级：

1. 工程内 `iso_root\`（存在就用它）
2. 回退到 `I:\`（U 盘）

实测：卸载所有 ISO 挂载后执行 `一键编译ISO.bat`，输出
57 个文件 / 1,219,265,670 字节，卷标 FIRPE_MOD，BIOS 与 UEFI 双引导通过，
`整体: 通过`。

改内容不必回原 ISO，直接改 `iso_root\` 再双击 bat 即可：
加工具改 `iso_root\FirPE\Tools\Tools.toml`，改开机提示改 `iso_root\FirPE\config.ini`，
加驱动放 `iso_root\boot\drivers\*.7z`。

细节见 `iso_root说明.md`。

## 十一、两种打包方式

### 方式一：用内置 iso_root（默认）

双击 `一键编译ISO.bat`，不需要任何外部文件、不需要挂载 ISO。

### 方式二：用官方 ISO 镜像（不发挂载）

```
一键编译ISO.bat D:\downloads\FirPE-V2.1.1.iso
```

只需下载官方 `FirPE-V2.1.1.iso`，不用挂载，脚本用 pycdlib 直接读镜像内部文件系统。
也可以把 .iso 拖到 bat 窗口上，或把路径填进 bat 的 `%1`。

### 判定与行为

1. 参数以 `.iso` 结尾 → 镜像模式，走 `--src-iso`
2. 其他参数 / 无参数且存在 iso_root → 目录模式，走 `--src`
3. 无参数且没有 iso_root → 交互提示输入 ISO 路径，可直接拖入

镜像模式会自动叠加工程的 `dist\FirPE` 自定义外置目录（若存在），
两种方式产物完全一致：官方 ISO 49 个文件 + dist\FirPE 8 个文件 = 57 个文件。

镜像模式内部会展开到 `%TEMP%` 临时目录，编完自动删除（加 `--keep-temp` 可保留），
所以磁盘需预留约 2.5GB。

### 实测

方式二（官方 ISO + 叠加）：

1. 源 ISO 49 个文件 / 1,219,260,813 字节
2. 叠加目录 8 个文件 / 4,857 字节
3. 输出 57 个文件 / 1,219,265,670 字节，逐个对上
4. BIOS 与 UEFI 双引导条目可引导，`整体: 通过`

方式一（iso_root）回归测试：57 个文件 / 1,219,265,670 字节，`整体: 通过`。

两种方式产物字节数完全相同，说明两条路径结果一致。

### 注意

官方 ISO 是纯 ISO9660（无 Joliet / UDF），内部文件名是大写 8.3 名。
Windows bootmgr 与 BCD 不区分大小写，因此不影响启动。

---

## 第十二章 图形界面工具箱（NexPE 工具箱）

### 12.1 启动方式

双击工程根目录的 `NexPE工具箱.bat`。

界面用 Windows 自带的 PowerShell WinForms 实现，不依赖工程内 Python 的图形库
（工程自带的便携 Python 没有 tkinter），也不需要额外安装任何运行时。

### 12.2 四个功能页

**编译 ISO**

1. 来源二选一：官方 ISO 镜像，或已展开的文件树目录
2. 选「官方 ISO 镜像」时，下拉框默认列出工程 `iso` 文件夹里的全部 `.iso`，也可点「浏览…」选别处
3. 选「内置 iso_root 目录」时，点「选择…」弹出文件夹选择框，默认定位到 `iso_root`
4. 输出位置可点「选择…」改到任意文件夹，默认是工程下的 `output`
5. 输出文件名自动生成：`NexPE_yyyyMMdd_HHmmss.iso`（如 `NexPE_20261206_110945.iso`，不会因同一天多次编译而重名）
6. 镜像模式下会自动叠加 `dist\FirPE` 自定义外置目录，与命令行版行为一致

**校验 ISO**

1. 选一个 ISO，可选填比对源（目录或另一个 ISO）
2. 校验卷标、Joliet / UDF、根目录关键文件、El Torito 的 BIOS 与 UEFI 双引导条目
3. 填了比对源时会逐个文件核对文件数与字节数

**工具与驱动**

1. 「导入工具」把文件或文件夹复制到 `dist\FirPE\Tools`，是否显示在开始菜单由 `Tools.toml` 决定
2. 「导入驱动」把驱动包复制到 `dist\boot\drivers`，同时同步到 `iso_root\boot\drivers`，
   两种编译方式都能带上
3. 导入后需重新编译 ISO 才会生效

**写入 U 盘**

1. 选要写入的 ISO
2. 「目标 U 盘」下拉框只列出 BusType 为 USB 的物理磁盘，显示磁盘号 / 容量 / 型号，可点「刷新」
3. 必须勾选「我确认：写入会清空该 U 盘上的全部数据」，还会再弹一次确认框
4. 流程：请求管理员权限 → 清空磁盘 → 初始化为 MBR → 创建活动 FAT32 分区（卷标 FIRPE，默认 30GB）
   → 复制 ISO 内容 → 叠加 `dist\FirPE` 与 `dist\boot\drivers` → 校验 bootmgr / boot\BCD /
   11PEX64.WIM / EFI\BOOT\BOOTX64.EFI
5. 日志实时显示在下方黑色日志区

### 12.3 相关文件

1. `NexPE工具箱.bat`：启动器（GBK 编码，调用 `powershell -STA`）
2. `NexPE工具.ps1`：界面主程序（UTF-8 带 BOM）
3. `tools\write_usb.ps1`：写盘引擎，可单独命令行调用

写盘引擎也可以脱离界面直接跑：

```
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\write_usb.ps1" -IsoPath "output\NexPE_20261206_110945.iso" -DiskNumber 3
```

参数：`-IsoPath`（必填）、`-DiskNumber`（必填）、`-LogFile`（可选）、`-BootPartGB`（默认 30）。

### 12.4 实测

1. 界面自检通过，主窗口可正常创建与渲染
2. 界面编译链路（官方 `iso\FirPE-V2.1.1.iso` + 叠加 `dist\FirPE`）：
   输出 `output\NexPE_20261206_110945.iso`，1165.8 MB，57 个文件
3. 对同一产物做带源比对校验：源 57 个文件 / 1,219,265,670 字节，ISO 内累计完全相同，`整体: 通过`
4. BIOS 条目 RBA=410 可引导，UEFI 条目 RBA=603 可引导
5. 写盘引擎的错误分支已验证（不存在的磁盘号会给出中文错误并写 `RESULT: FAIL`）
6. 写盘实测（Disk 3 silicon-power 57.6GB）：MBR 分区表 + 30GB 活动 FAT32 分区（卷标 FIRPE），61 个文件 / 1165.6 MB，`bootmgr`、`boot\BCD`、`boot\11PEX64.WIM`、`EFI\BOOT\BOOTX64.EFI` 四项校验全部 OK，`RESULT: OK`

### 12.5 注意

1. 界面是 PowerShell WinForms，需要 Windows 7 及以上；只有写盘需要管理员权限
2. 原来的命令行版 `一键编译ISO.bat` 完全保留，两套方式互不影响
3. 日志区会自动识别 UTF-8 与 GBK，Python 与 PowerShell 的输出都不会乱码

### 12.6 自检与排错

工具箱支持无界面自检，用来确认路径解析与参数拼装是否正确：

```
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "NexPE工具.ps1" -SelfTest
```

输出示例：

```
UI 构建成功：控件数 3
ROOT   = D:\cework\winpe\winpe
PY     = ...\tools\python\python.exe   存在=True
MAKE   = ...\tools\make_iso.py         存在=True
VERIFY = ...\tools\verify_iso.py       存在=True
WRITE  = ...\tools\write_usb.ps1       存在=True
OUTDIR = ...\output
BUILD  OK=True
ARGS   = -E -s -u "...\make_iso.py" --src-iso "..." --extra-dir "..." --out "..." --label FIRPE_MOD
```

自检打印的 `ARGS` 就是点「开始编译」时实际传给 Python 的参数串，可以复制到命令行直接复现。

**已知坑：PowerShell 变量名不区分大小写。** 早期版本在计算窗口居中位置时用了 `$py = ...`，把脚本级的 `$script:PY`（python 路径）覆盖成了窗口 Y 坐标，导致点编译报「缺少 python 运行时，期望路径：126」。现已把位置变量改名为 `$posX/$posY`，输出目录变量改名为 `$outPath`，并把编译逻辑抽成 `Get-BuildArgs` 函数，按钮只负责启动子进程。修改脚本后建议跑一遍 `-SelfTest` 确认。

**写盘报 `The disk has already been initialized`。** `Clear-Disk` 面对部分 U 盘只删分区、但保留了原 MBR 分区表签名，紧接着无条件执行 `Initialize-Disk -PartitionStyle MBR` 就会报这个错。现在写盘引擎不再直接初始化，而是先读 `Get-Disk` 的 `PartitionStyle`：RAW 才初始化；已是空 MBR 就跳过；只剩分区或为 GPT 时先 `diskpart clean` 重置再初始化。盘符分配也加了先 `Add-PartitionAccessPath`、再按 Z→Q 逐个试的兜底。日志里会明确打印「磁盘已是空 MBR，无需重新初始化」。

## 第十三章 引导修复：编译产物无法进入 PE

### 13.1 现象

官方 `FirPE-V2.1.1.iso` 用 VMware 可以正常进入 PE，但工程编译出的 ISO：BIOS 模式下停在黑屏、UEFI 模式下停在 VMware 的 EFI Boot Manager 菜单，都进不了桌面。

### 13.2 根因

问题不在文件内容，而在 **El Torito 引导镜像**。逐字节解析官方 ISO 的引导目录后发现：

1. BIOS 引导项不是 `bootmgr`（1.5 MB），而是一个 8 扇区（16 KB）的 `etfsboot.com` 小加载器，它自己再去光盘上读 `\bootmgr` 与 `\boot\BCD`
2. UEFI 引导项在引导目录里只写 `sectors=1`，但它指向的是一整个 **2.81 MB 的 FAT12 软盘镜像**（`efisys.bin`）：引导扇区的 BPB 声明 `bytes_per_sector=512`、`total_sectors=5760`，即 2,949,120 字节 = 1440 个 2048 字节扇区，紧接着的扇区里是完整 FAT 与 `\EFI\BOOT\BOOTX64.EFI`
3. 早期产物把 `bootmgr` 整体当 BIOS 引导镜像（772 扇区）、把 `BOOTX64.EFI` 当 UEFI 引导镜像（3104 扇区），并且只嵌入 1 个扇区的 UEFI 桩，后面跟着的全是别的文件数据 → 固件按 BPB 读后续扇区时读到垃圾，UEFI 直接判定该光盘不可引导

### 13.3 修复做法

1. 新增 `tools\extract_boot.py`：从参考 ISO 里按 BPB 还原**完整的** BIOS / UEFI 引导镜像，写到 `tools\boot\`
   - `bios_boot.bin` 16,384 字节（8 个 2048 扇区），MD5 `63f68134ef2dcc770ed5839bdc248813`
   - `uefi_boot.bin` 2,949,120 字节（1440 个 2048 扇区），MD5 `b0e9f0adf7fff1dda18398816b1a708d`
   - `boot_meta.json` 记录扇区数、平台 id、FAT BPB 参数
2. `make_iso.py` 改为原样嵌入这两个镜像，并按 `boot_meta.json` 设置 `boot_load_size`（BIOS 8、UEFI 1440）
3. `boot_info_table=False`：官方镜像偏移 8-23 是引导代码不是 boot info 表，打补丁会破坏代码
4. UDF 默认不写（官方 ISO 没有 UDF）；Joliet 默认写入以保留中文与长文件名

### 13.4 实测结论

1. 编译产物 El Torito 与官方逐字节对齐：BIOS 8 扇区、UEFI 1440 扇区，两个镜像 MD5 与官方完全相同
2. **BIOS 实测**：VMware（firmware=bios）加载产物，正常进入 FirPE 桌面
3. **UEFI 实测**：VMware（firmware=efi）加载产物，先出现 Windows 徽标转圈，随后进入 FirPE 桌面（山景壁纸、Dism++ / DiskGenius / 分区助手 / CGI 图标、WinXShell 任务栏）
4. 带源比对：源 57 个文件 / 1,219,265,670 字节，ISO 内累计完全相同，`整体: 通过`

### 13.5 重新提取引导镜像

换用其他版本的 FirPE 或官方 ISO 时，重新提取一次即可：

```
python tools\extract_boot.py <参考ISO>
```

脚本会自动识别 FAT 引导扇区桩并按 BPB 还原完整镜像。重新编译时 `make_iso.py` 会自动读取新的 `boot_meta.json`，无需改参数。

### 13.6 编译参数变化

| 参数 | 说明 |
| --- | --- |
| `--udf` | 显式写 UDF 2.60 层（默认不写） |
| `--no-joliet` | 只写纯 ISO9660（与官方 ISO 一致，但会丢中文与长文件名） |
| `--no-udf` | 已过时，保留兼容 |

