@echo off
rem ============================================================
rem  自定义钩子 - 自定义工具加载完成后执行
rem  放置位置：<U盘>:\FirPE\Hooks\afterDesktop.cmd
rem  说明：官方 afterDesktop.cmd 执行完毕后会调用本文件（同名覆盖）
rem ============================================================

rem 为所有磁盘上的 \Software 目录创建桌面快捷方式（示例）
for %%d in (Z Y X W V U T S R Q P O N M L K J I G F E D C) do (
    if exist "%%d:\Software\" (
        PECMD LINK "%Desktop%\软件_%%d","%%d:\Software",,"%%SystemRoot%%\system32\shell32.dll#7",0
    )
)

exit /b 0
