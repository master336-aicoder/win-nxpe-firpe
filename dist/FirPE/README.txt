# 覆盖目录（桌面）
#
# 放进本目录的文件会被原样复制到 PE 的桌面（X:\Users\Default\Desktop）。
# 适合放 .lnk 快捷方式、说明文件、常用脚本。
#
# 注意：FirPE 的判定顺序是 <U盘>:\FirPE\ 下的以下目录：
#   Tools      便携工具，自动建快捷方式（支持 exe / 文件夹 / 7z / zip / rar / wim）
#   Startup    开机自动运行（支持 exe / cmd / bat / lnk / reg）
#   System     系统镜像目录（放 wim / esd / iso 会生成桌面快捷方式）
#   Resource   Edgeless 插件包（*.7z）
#   Hooks     自定义钩子，放与官方同名的 beforeBoot.cmd / afterBoot.cmd /
#             beforeDesktop.cmd / afterDesktop.cmd / onBootFinished.cmd，
#             会在官方脚本执行完之后被调用
