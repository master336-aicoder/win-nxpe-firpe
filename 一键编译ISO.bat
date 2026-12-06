@echo off
setlocal enabledelayedexpansion
chcp 936 >nul
title FirPE 开源 PE 系统 - 一键编译 ISO

rem ============================================================
rem  一键编译 ISO（两种打包方式）
rem
rem  用法：一键编译ISO.bat [源] [输出ISO] [--selftest]
rem
rem   方式一：用工程内置 iso_root（不需要任何外部文件）
rem        一键编译ISO.bat
rem
rem   方式二：用官方 ISO 镜像（不需要挂载，直接读镜像）
rem        一键编译ISO.bat D:\downloads\FirPE-V2.1.1.iso
rem
rem   [源] 可以是目录、盘符、或 .iso 文件路径
rem   不带参数时优先用 本目录\iso_root，没有则提示输入 ISO 路径
rem ============================================================

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "TOOLS=%ROOT%\tools"
set "PY=%TOOLS%\python\python.exe"

echo ============================================================
echo   FirPE 开源 PE 系统 - 一键编译 ISO
echo ============================================================
echo.

if not exist "%TOOLS%\make_iso.py"  goto :notools
if not exist "%TOOLS%\verify_iso.py" goto :notools
if not exist "%TOOLS%\selftest.py"  goto :notools
if not exist "%TOOLS%\pylib\pycdlib" goto :notools
if not exist "%PY%" goto :notools

rem ---------- 隔离外部 Python 环境 ----------
set "PYTHONHOME="
set "PYTHONPATH="
set "PYTHONSTARTUP="
set "PYTHONNOUSERSITE=1"
set "PYRUN=%PY% -E -s"

set "PYVERFILE=%TEMP%\firpe_pyver_%RANDOM%.txt"
"%PY%" -E -s -V > "%PYVERFILE%" 2>&1
set "PYVER="
if exist "%PYVERFILE%" (
    set /p PYVER=<"%PYVERFILE%"
    del /q "%PYVERFILE%" >nul 2>nul
)
if "%PYVER%"=="" (
    echo [错误] 工程内置 Python 无法运行
    echo        %PY%
    echo        可能原因：缺 VC 运行库、被杀软隔离、或系统位数不匹配。
    echo        请单独执行 tools\python\python.exe -V 查看具体报错。
    goto :fail
)
echo [工具] 工程内置 %PYVER%
echo.

rem ---------- 解析参数 ----------
set "DO_SELFTEST="
set "SRC=%~1"

if /i "%SRC%"=="--selftest" (
    set "DO_SELFTEST=1"
    set "SRC="
)

if "%SRC%"=="" if not defined DO_SELFTEST (
    if exist "%ROOT%\iso_root\bootmgr" (
        set "MODE=dir"
        set "SRC=%ROOT%\iso_root"
    ) else (
        echo 没有找到内置 iso_root，请提供官方 ISO 镜像路径。
        echo 可以直接把 .iso 文件拖到这个窗口，然后回车。
        echo.
        set /p "SRC=ISO 路径: "
        if "!SRC!"=="" goto :usage
    )
)

rem 去掉拖拽带进来的引号
set "SRC=!SRC:"=!"

rem 判断来源类型：.iso 结尾按镜像处理，其余按目录处理
set "MODE=dir"
if /i "!SRC:~-4!"==".iso" set "MODE=iso"

set "OUT=%~2"
if /i "!OUT!"=="--selftest" (
    set "DO_SELFTEST=1"
    set "OUT="
)
if "!OUT!"=="" set "OUT=%ROOT%\FirPE-Mod.iso"

rem ---------- 工具链自检 ----------
echo 工具链自检 ...
%PYRUN% "%TOOLS%\selftest.py"
if errorlevel 1 (
    echo.
    echo [错误] 工具链自检未通过，已停止。
    goto :fail
)
if defined DO_SELFTEST (
    echo.
    echo 自检模式，未执行编译。
    goto :ok
)
echo.

rem ---------- 分模式检查来源 ----------
if /i "!MODE!"=="iso" (
    if not exist "!SRC!" (
        echo [错误] ISO 文件不存在：!SRC!
        goto :usage
    )
    echo [来源] ISO 镜像 !SRC!
    echo        （直接读镜像内容，不需要挂载）
    set "VERIFYSRC=!SRC!"
    rem 官方 ISO 里没有工程的自定义外置目录，打包时自动叠加进去
    set "EXTRADIR="
    set "EXTRADIR_VERIFY="
    if exist "%ROOT%\dist\FirPE\config.ini" (
        set EXTRADIR=--extra-dir "%ROOT%\dist\FirPE"
        set EXTRADIR_VERIFY="%ROOT%\dist\FirPE"
        echo [叠加] 工程自定义外置目录 dist\FirPE
    )
) else (
    pushd "!SRC!" 2>nul
    if errorlevel 1 (
        echo [错误] 源目录不存在：!SRC!
        goto :usage
    )
    set "SRC=!CD!"
    popd
    if not "!SRC:~-1!"=="\" set "SRC=!SRC!\"

    if not exist "!SRC!bootmgr" (
        echo [错误] !SRC! 下没有 bootmgr
        goto :usage
    )
    if not exist "!SRC!boot\BCD" (
        echo [错误] !SRC! 下没有 boot\BCD
        goto :usage
    )
    if not exist "!SRC!EFI\BOOT\BOOTX64.EFI" (
        echo [错误] !SRC! 下没有 EFI\BOOT\BOOTX64.EFI
        goto :usage
    )
    if not exist "!SRC!boot\11PEX64.WIM" (
        echo [警告] !SRC! 下没有 boot\11PEX64.WIM
        echo        打出的 ISO 可以启动到菜单，但可能进不了 PE 桌面。
        echo.
    )
    rem 传给 python 的路径若以反斜杠结尾，"I:\" 里的 \" 会被命令行解析器
    rem 当成转义引号吞掉后面的 --out，双写反斜杠即可。
    set "SRCARG=!SRC!"
    if "!SRCARG:~-1!"=="\" set "SRCARG=!SRCARG!\"
    echo [来源] 目录 !SRC!
    set "VERIFYSRC=!SRCARG!"
)

echo [输出]   !OUT!
echo [卷标]   FIRPE_MOD
echo.
echo 开始编译（约 1.2GB，通常 1-3 分钟；从 ISO 读会多花 1-2 分钟展开）...
echo.

rem ---------- 编译 ----------
if /i "!MODE!"=="iso" (
    %PYRUN% "%TOOLS%\make_iso.py" --src-iso "!SRC!" !EXTRADIR! --out "!OUT!" --label FIRPE_MOD
) else (
    %PYRUN% "%TOOLS%\make_iso.py" --src "!SRCARG!" --out "!OUT!" --label FIRPE_MOD
)
if errorlevel 1 goto :fail

rem ---------- 校验产物 ----------
echo.
echo 校验引导与文件完整性 ...
echo.
if /i "!MODE!"=="iso" (
    %PYRUN% "%TOOLS%\verify_iso.py" "!OUT!" "!VERIFYSRC!" !EXTRADIR_VERIFY!
) else (
    %PYRUN% "%TOOLS%\verify_iso.py" "!OUT!" "!VERIFYSRC!"
)
if errorlevel 1 (
    echo.
    echo [警告] 校验未全部通过，请参考上面逐项结果。
    echo        镜像已生成，但建议核查后再使用。
    goto :ok
)

echo.
echo ============================================================
echo   编译完成并通过校验
echo   !OUT!
echo ============================================================
echo.
echo 可直接挂到虚拟机启动，或用 Rufus 写入 U 盘。
goto :ok

:notools
echo [错误] 工具链不完整
echo.
if not exist "%TOOLS%\make_iso.py"   echo   缺少 tools\make_iso.py
if not exist "%TOOLS%\verify_iso.py" echo   缺少 tools\verify_iso.py
if not exist "%TOOLS%\selftest.py"   echo   缺少 tools\selftest.py
if not exist "%TOOLS%\pylib\pycdlib" echo   缺少 tools\pylib\pycdlib
if not exist "%PY%"                  echo   缺少 tools\python\python.exe
echo.
echo 请确认 tools 目录完整（拷贝工程时不要遗漏 tools\python 和 tools\pylib）。
goto :fail

:usage
echo.
echo 用法：一键编译ISO.bat [源] [输出ISO]
echo.
echo   方式一（内置）：直接双击，使用本目录\iso_root
echo   方式二（官方 ISO）：一键编译ISO.bat D:\downloads\FirPE-V2.1.1.iso
echo                       不需要挂载，脚本会直接读镜像内容
echo.
echo   [源] 也可以是 U 盘盘符或任意已展开目录，如 I:\
echo   输出默认 本目录\FirPE-Mod.iso
echo   加 --selftest 只做工具链自检，不编译。
echo.

:fail
echo.
pause
exit /b 1

:ok
echo.
pause
exit /b 0