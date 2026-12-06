FirPE gitlab仓库： https://github.com/FirPE-Team

FirPE  iso镜像地址：： C:\\Users\\Administrator\\Downloads\\FirPE-V2.1.1.iso

FirPE iso镜像说明地址：： C:\\Users\\Administrator\\Downloads\\FirPE-V2.1.1.txt


以 \*\*FirPE 为基座\*\*，按“DISM 固化基础驱动 → FirPE 原生外置目录承载重量级工具 → DriverInstaller 补全动态驱动与 Wi-Fi”的顺序执行。全程不需要编写 PECMD 脚本，FirPE 的 `config.ini` 和原生目录结构已经覆盖了自动加载逻辑。



\---



\### 阶段一：制作 FirPE 启动盘，定位 boot.wim



\*\*步骤 1.1 下载与制作\*\*



从 FirPE 官网下载写入器（如 `FirPE-V2.x.x.exe`），插入 U 盘，以管理员身份运行。点击“全新制作”，默认配置即可。制作完成后，U 盘会被分为隐藏的 PE 区和可见的数据区，可见区用于存放后续的外置工具和驱动包。



\*\*步骤 1.2 定位 boot.wim\*\*



用 \*\*BOOTICEx64\*\*（或 FirPE 自带的隐藏分区显示功能）给隐藏分区分配一个盘符。FirPE 的 `boot.wim` 通常位于隐藏分区根目录的 `\\sources\\` 下，路径形如 `X:\\sources\\boot.wim`。将其复制到电脑本地一个工作目录（例如 `C:\\PEwork\\`），后续所有 DISM 操作都在本地副本上进行，避免直接修改 U 盘中的文件。





\### 阶段二：DISM 注入存储与网卡驱动（固化到内核）



\*\*这一步只注入“没有它 PE 就起不来或联不了网”的驱动：Intel VMD、NVMe 存储控制器，以及你确定目标机器所需的有线网卡。其余驱动全部外置。\*\*



\*\*步骤 2.1 挂载 boot.wim\*\*



以管理员身份打开命令提示符，执行：



```cmd

dism /Mount-Image /ImageFile:"C:\\PEwork\\boot.wim" /index:2 /MountDir:"C:\\PEwork\\mount"

```



`index:2` 通常对应 PE 的维护环境镜像；如果返回错误提示索引不存在，改用 `/index:1` 重试。



\*\*步骤 2.2 批量注入驱动\*\*



将 VMD、NVMe 以及网卡的 `.inf` 驱动按类别放入 `C:\\PEwork\\Drivers\\` 下的子目录（如 `VMD\\`、`NVMe\\`、`NIC\\`），然后执行：



```cmd

dism /Image:"C:\\PEwork\\mount" /Add-Driver /Driver:"C:\\PEwork\\Drivers" /Recurse /ForceUnsigned

```



`/Recurse` 会扫描整个 `Drivers` 目录及其子目录，把所有 `.inf` 驱动一次性注入。`/ForceUnsigned` 用于绕过部分厂商驱动签名不合规导致的拒绝；如果全部驱动都有正规签名，可以去掉此参数。



\*\*步骤 2.3 卸载并提交\*\*



```cmd

dism /Unmount-Image /MountDir:"C:\\PEwork\\mount" /Commit

```



将修改后的 `boot.wim` 覆盖回 U 盘隐藏分区的 `\\sources\\boot.wim`，完成内核侧的基础驱动固化。





\### 阶段三：启用网络初始化（FirPE config.ini）



FirPE 的 `config.ini` 位于 U 盘可见区的 `\\FirPE\\` 目录下。用记事本打开，确认或添加网络段：



```ini

\[网络和Internet]

自动连接已保存网络=1

```



如果需要固定 IP 或 DNS，可以在此段中显式指定 `IP=` 和 `DNS=`。FirPE 启动时会自动读取该配置并触发网络初始化，不需要额外调用 `wpeutil InitializeNetwork`。





\### 阶段四：建立 FirPE 原生外置目录，放置工具与驱动包



FirPE 原生支持三个外置目录，\*\*放入即自动加载，无需脚本\*\*。在 U 盘可见区根目录的 `\\FirPE\\` 下操作：



\*\*4.1 \\FirPE\\Tools\\ — 浏览器、DiskGenius、远程工具\*\*



将便携版软件直接放入此目录。支持\*\*单文件 `.exe`\*\*、\*\*绿色软件文件夹\*\*，以及 \*\*`.7z` / `.zip` / `.rar` / `.wim` 压缩包\*\*（无需解压）。FirPE 启动后会自动识别主程序，在桌面和开始菜单创建快捷方式。



按需放入：

\- \*\*浏览器\*\*：`360极速浏览器精简版.exe` 或 `Chrome便携版.7z`（外置，内核零增长）

\- \*\*磁盘工具\*\*：`DiskGenius.exe`（单文件 PE 版）

\- \*\*远程工具\*\*：`RustDesk.exe` 或 `AnyDesk便携版.exe`



\*\*4.2 \\FirPE\\Drivers\\ — 外置驱动包（供 FirPE 启动时自动扫描）\*\*



将非必需的驱动（显卡、声卡、特殊外设）打包为 \*\*`.7z` / `.zip` / `.rar` / `.wim` / `.cab`\*\* 放入此目录，FirPE 启动时会自动扫描并加载。这与阶段二的 DISM 固化不冲突：DISM 固化的是“保底驱动”，这里放的是“补充驱动”。



\*\*4.3 \\FirPE\\Startup\\ — 需要进入桌面后立即运行的程序\*\*



如果某个工具需要在 PE 启动后自动执行（例如 PENetwork 的 `/autostart`），将可执行文件放入 `\\FirPE\\Startup\\`，FirPE 会在进入桌面后自动运行它。





\### 阶段五：集成 KuerPE DriverInstaller（补全 Wi-Fi 与按需驱动安装）



FirPE 原生目录不直接处理 Wi-Fi 自动连接和按压缩包精准匹配驱动，用 \*\*KuerPE DriverInstaller\*\* 补全这一块。



\*\*步骤 5.1 获取工具\*\*



从 KuerPE 官网下载 `DriverInstaller.exe`（纯 C 编写，约 770KB，零外部依赖，可在最小化 PE 中直接运行）。



\*\*步骤 5.2 放置与配置\*\*



在 U 盘可见区建立 `\\PETools\\Driver\\` 目录，放入 `DriverInstaller.exe`。将需要动态加载的驱动按格式整理为 `.7z` / `.zip` / `.rar` 压缩包，放在同一目录或其子目录下。如果需要 Wi-Fi 自动连接，在 `DriverInstaller.exe` 同目录放置 `wifi.ini`：



```ini

\[wifi]

SSID=MyWiFi

Password=12345678

Auth=WPA2PSK

```



DriverInstaller 在安装完驱动后会自动读取该文件并连接 Wi-Fi。



\*\*步骤 5.3 创建入口\*\*



在 `\\FirPE\\Startup\\` 中放一个指向 `DriverInstaller.exe` 的快捷方式，或直接在 PE 启动后从桌面/开始菜单手动运行它。运行后选择驱动包目录，点击“开始执行安装”即可完成动态驱动安装和 Wi-Fi 连接。





\### 阶段六：验证与收尾



\*\*6.1 新机器验证\*\*



在一台 Intel 12 代以上（VMD 开启）的机器上启动 U 盘，确认：

\- PE 能识别硬盘（验证阶段二 VMD/NVMe 注入生效）

\- 网络图标正常，能获取 IP（验证阶段三网络初始化）

\- 桌面/开始菜单出现 `\\FirPE\\Tools\\` 中放入的浏览器、DiskGenius 快捷方式



\*\*6.2 旧机器验证\*\*



在一台 Legacy BIOS 老机器上启动，确认 FirPE 的双启动兼容性未受影响（FirPE 原生支持 BIOS/UEFI 双启动，本方案未改动引导结构，通常无需额外处理）。



\*\*6.3 按需迭代\*\*



每次只往 `\\FirPE\\Tools\\` 或 `\\PETools\\Driver\\` 中增加\*\*一个\*\*新工具或驱动包，重启 PE 验证加载正常后，再增加下一个。避免一次性放入过多项目，导致加载冲突时难以定位来源。





\### 方案要点回顾



| 层 | 位置 | 承载内容 | 加载方式 |

|---|---|---|---|

| 内核固化 | `boot.wim`（DISM） | VMD、NVMe、基础有线网卡 | PE 启动时自动加载 |

| FirPE 外置工具 | `\\FirPE\\Tools\\` | 浏览器、DiskGenius、远程工具 | FirPE 自动创建快捷方式 |

| FirPE 外置驱动 | `\\FirPE\\Drivers\\` | 显卡/声卡/外设驱动压缩包 | FirPE 启动时自动扫描加载 |

| 动态驱动 + Wi-Fi | `\\PETools\\Driver\\` | DriverInstaller + 驱动包 + wifi.ini | 手动或 Startup 触发运行 |



整个过程中，`boot.wim` 只增加你确定“必须内置”的少量驱动，其余功能全部由 U 盘可见区的外置目录承载。FirPE 的原生目录机制省去了编写 PECMD 挂载脚本的步骤，是当前基座下最短、最不易出错的操作路径。

