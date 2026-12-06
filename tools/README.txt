tools 目录 —— ISO 打包工具链（离线自带，拷到别的机器可直接用）

一、目录内容

  python\              便携版 Python 3.12.10 x64 运行时（约 61MB，含标准库）
  pylib\pycdlib\       纯 Python 的 ISO9660 / Joliet / UDF 构建库 1.22.0
  pylib\pycdlib-1.22.0.dist-info\   版本元数据
  make_iso.py          ISO 构建器：把 PE 目录树打成可启动 ISO
  extract_boot.py      从参考 ISO 提取 El Torito 引导镜像（BIOS / UEFI）
  dump_eltorito.py     引导目录解析工具：打印 PVD、引导记录、每个 entry 的 rba/扇区数/md5
  boot\                提取出的引导镜像（make_iso.py 直接嵌进 ISO）
    bios_boot.bin        16,384 字节 / 8 个 2048 扇区（etfsboot 小加载器）
    uefi_boot.bin        2,949,120 字节 / 1440 个 2048 扇区（完整 FAT12 软盘镜像）
    boot_meta.json       扇区数、平台 id、FAT BPB 参数
  verify_iso.py        ISO 校验器：检查双启动引导项 + 逐文件比对大小
  selftest.py          工具链自检：不依赖 PE 文件，验证本机能否编译

不需要安装 Python，不需要 ADK / oscdimg，不需要联网。
python 目录内已自带 vcruntime140.dll、python312.dll，独立可运行。

二、在其他机器上使用

最小拷贝清单（拷这几个就能编译）：

  tools\               整个目录，不要裁剪（python 与 pylib 缺一不可）
  一键编译ISO.bat
  iso_root\            从原 ISO 抽出的 PE 文件树（约 1.16GB，可选）

也可以只给一个官方 ISO 文件，完全不拷贝 iso_root：

  一键编译ISO.bat D:\downloads\FirPE-V2.1.1.iso

注：FirPE-ISO工具链.zip 只含工具链，不含 iso_root（体积原因）。

拷过去后双击 一键编译ISO.bat 即可。首次建议先跑自检：

  一键编译ISO.bat --selftest

系统要求：Windows 7 及以上 / 64 位。
不需要 .NET Framework，不需要预装 Python，不需要管理员权限。

三、一键用法（两种打包方式）

方式一：用工程内置 iso_root（不需要任何外部文件）

  一键编译ISO.bat

方式二：用官方 ISO 镜像（不需要挂载，直接读镜像内容）

  一键编译ISO.bat D:\downloads\FirPE-V2.1.1.iso

其他形式：

  一键编译ISO.bat D:\pe_root           指定目录
  一键编译ISO.bat I:\ D:\out\x.iso     指定源与输出
  一键编译ISO.bat --selftest           只做工具链自检，不编译

来源判定规则：参数以 .iso 结尾 → 镜像模式；否则 → 目录模式。
不带参数时：有 iso_root 就用它，没有就提示输入 ISO 路径（可拖拽）。

镜像模式会自动叠加工程的 dist\FirPE 自定义外置目录（若存在），
所以两种方式的产物一致（均为 57 个文件）：
  官方 ISO 49 个文件 + dist\FirPE 8 个文件

镜像模式内部会把 ISO 内容展开到 %TEMP% 的临时目录，编完自动删除；
需要保留排查时加 --keep-temp。因此磁盘需留有约 2.5GB 空间。

源内容要求：
  bootmgr
  boot\BCD
  boot\11PEX64.WIM        （缺了只警告，能进菜单但进不了桌面）
  EFI\BOOT\BOOTX64.EFI

四、单独调用

  tools\python\python.exe -E -s tools\make_iso.py --src I:\ --out D:\x.iso --label FIRPE_MOD
  tools\python\python.exe -E -s tools\make_iso.py --src-iso D:\FirPE-V2.1.1.iso --out D:\x.iso --label FIRPE_MOD --extra-dir D:\cework\winpe\winpe\dist\FirPE

参数：
  --src       源目录（盘符或目录）
  --src-iso   源 ISO 镜像，与 --src 二选一
  --out       输出 ISO 路径，必填
  --label     卷标，默认 FIRPE
  --extra-dir 镜像模式下额外叠加的目录，可多次
  --udf       显式写 UDF 2.60 层（默认不写，官方 ISO 也没有 UDF）
  --no-joliet 只写纯 ISO9660（与官方 ISO 一致，但会丢中文与长文件名）
  --no-udf    已过时，保留兼容
  --keep-temp 保留从镜像展开的临时目录

校验：

  tools\python\python.exe -E -s tools\verify_iso.py D:\x.iso I:\
  tools\python\python.exe -E -s tools\verify_iso.py D:\x.iso D:\FirPE-V2.1.1.iso D:\cework\winpe\winpe\dist\FirPE

第二个参数可以是目录或 .iso；镜像模式下后续参数为额外叠加的目录。

五、生成的镜像结构

  ISO9660 Level 3    引导与老系统兼容层（名字只保留 A-Z 0-9 _ 和单个点）
  Joliet             Windows 下显示原始文件名（含中文），默认开启
  UDF 2.60           默认不写（官方 FirPE ISO 也是纯 ISO9660 + El Torito）

  El Torito 引导目录（与官方 ISO 逐字节一致）
    validation platform = 0x00（x86）
    BIOS 初始条目     \BOOT\ETFSBOOT.BIN   8 扇区 / 16KB，etfsboot 小加载器
    UEFI 段（0xEF）   \BOOT\EFIBOOT.BIN    1440 扇区 / 2.81MB，完整 FAT12 软盘镜像

  关键：UEFI 引导镜像必须整段嵌入。引导扇区里的 BPB 声明 total_sectors=5760
  （512 字节扇区）＝ 2,949,120 字节；只嵌 1 个扇区会让固件按 BPB 读到后面的
  其他文件数据，从而判定光盘不可 UEFI 引导（卡在 EFI Boot Manager 菜单）。

  更换 FirPE 版本时重新提取一次即可：
    python tools\extract_boot.py <参考ISO>


六、故障排查

问题：提示「工程内置 Python 无法运行」
  先单独执行 tools\python\python.exe -V 看报错。
  常见原因：被杀软隔离（加白名单）、32 位系统（需 64 位）、
  目录被裁剪（python312.dll / vcruntime140.dll 缺失）。

问题：自检卡在「生成并读回 ISO」失败
  多半是 %TEMP% 不可写或磁盘满。清一下临时目录再试。

问题：编译报「无法覆盖已有文件」
  目标 ISO 正被挂载或占用。先在资源管理器里卸载该 ISO，或换个输出名。

问题：ISO9660 层中文名变成下划线
  这是 ISO9660 规范限制（只允许 A-Z 0-9 _ 和单个点）。
  中文原名完整保留在 Joliet / UDF 层，Windows 挂载和 PE 读取都是原名。

问题：中文显示乱码
  bat 文件是 GBK 编码，配合 chcp 936 使用。
  在非中文系统上只影响 echo 文字显示，不影响实际编译。

问题：输出大于 4GB
  默认不写 UDF，单个文件上限受 ISO9660 L3 限制。需要超大单文件时加 --udf，
  也不要把输出放在 FAT32 分区。

问题：编译出的 ISO 能进 BIOS 却进不了 UEFI
  多半是 UEFI 引导镜像被替换成了别的东西。确认 tools\boot\uefi_boot.bin
  为 2,949,120 字节（1440 扇区），MD5 b0e9f0adf7fff1dda18398816b1a708d。
  不对就重跑 python tools\extract_boot.py <官方ISO> 再编译。

问题：写盘报 The disk has already been initialized
  Clear-Disk 对部分 U 盘只删分区、保留了原 MBR 签名，紧接着无条件
  Initialize-Disk -PartitionStyle MBR 就会报这个错。当前版本已改为先读
  PartitionStyle 再决定：RAW 才初始化，已是空 MBR 就跳过，有残留分区或
  仍为 GPT 时先 diskpart clean 重置。日志会出现「磁盘已是空 MBR，无需
  重新初始化」，属正常。

问题：写盘报「无法为目标分区分配盘符」
  盘符被其它 U 盘、虚拟光驱或网络盘占满。断开不用的设备后重试；引擎
  已会先自动分配，失败时按 Z→Q 倒序找空盘符，仍失败说明真的没有了。

七、实测记录

本机（Windows 11 26300，无 ADK、无系统 Python 依赖）：
  - 58 个文件、1,219,266,904 字节，逐文件一致
  - 卷标 FIRPE_MOD，BIOS + UEFI 双引导条目均可引导
  - 移至 C:\Users\...\Temp\iso_portable 独立目录再跑，结果同上

引导修复后（v3）：
  - 57 个文件、1,219,265,670 字节，带源比对 `整体: 通过`
  - El Torito：BIOS 8 扇区 MD5 63f68134…、UEFI 1440 扇区 MD5 b0e9f0ad…，与官方完全一致
  - VMware 实测：BIOS 与 UEFI 两种固件都能进入 FirPE 桌面

写盘（Disk 3, silicon-power 57.6GB）：
  - MBR 分区表 + 30GB 活动分区，FAT32，卷标 FIRPE
  - 61 个文件 / 1,165.6 MB，四项引导文件校验全部 OK，RESULT: OK

八、许可

pycdlib 1.22.0：GNU LGPL v2.1，源码 https://github.com/clalancette/pycdlib
Python 3.12.10：PSF License
本工程脚本：随 FirPE 修改版一并按 MPL 2.0 发布