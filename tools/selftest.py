#!/usr/bin/env python
# -*- coding: utf-8 -*-
r"""
selftest.py —— 工具链自检（不依赖 PE 源文件）

检查内容：
  1. Python 版本与位数
  2. pycdlib 能否导入、版本号
  3. 能否在临时目录生成带 BIOS + UEFI 双启动的 ISO
  4. 能否把生成的 ISO 读回并校验引导条目

只要全部通过，就说明这台机器能正常编译 PE 的 ISO。
"""

import os
import shutil
import struct
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "pylib"))

FAIL = []


def check(title, fn):
    try:
        detail = fn()
        print("[通过] %s%s" % (title, (" — " + detail) if detail else ""))
    except Exception as exc:
        print("[失败] %s — %s" % (title, exc))
        FAIL.append(title)


def t_python():
    if sys.version_info < (3, 7):
        raise RuntimeError("需要 Python 3.7 及以上，当前 %s" % sys.version.split()[0])
    bits = 64 if sys.maxsize > 2 ** 32 else 32
    return "%s / %d 位 / %s" % (sys.version.split()[0], bits, sys.executable)


def t_import():
    import pycdlib
    ver = "未知版本"
    try:
        from importlib.metadata import version
        ver = version("pycdlib")
    except Exception:
        try:
            ver = pycdlib.__version__
        except Exception:
            pass
    return "pycdlib %s" % ver


def t_build_and_read():
    import pycdlib

    tmp = tempfile.mkdtemp(prefix="iso_selftest_")
    try:
        root = os.path.join(tmp, "src")
        os.makedirs(os.path.join(root, "EFI", "BOOT"))
        boot_bin = b"\xEB" * 2048
        with open(os.path.join(root, "BOOTMGR"), "wb") as f:
            f.write(b"\x00" * 2048)
        with open(os.path.join(root, "EFI", "BOOT", "BOOTX64.EFI"), "wb") as f:
            f.write(boot_bin)
        with open(os.path.join(root, "readme.txt"), "wb") as f:
            f.write(b"selftest")

        out = os.path.join(tmp, "selftest.iso")
        iso = pycdlib.PyCdlib()
        iso.new(interchange_level=3, joliet=3, udf="2.60", vol_ident="SELFTEST")
        iso.add_directory(iso_path="/EFI", joliet_path="/EFI", udf_path="/EFI")
        iso.add_directory(iso_path="/EFI/BOOT", joliet_path="/EFI/BOOT", udf_path="/EFI/BOOT")
        iso.add_file(os.path.join(root, "BOOTMGR"), iso_path="/BOOTMGR;1",
                     joliet_path="/BOOTMGR", udf_path="/BOOTMGR")
        iso.add_file(os.path.join(root, "EFI", "BOOT", "BOOTX64.EFI"),
                     iso_path="/EFI/BOOT/BOOTX64.EFI;1",
                     joliet_path="/EFI/BOOT/BOOTX64.EFI",
                     udf_path="/EFI/BOOT/BOOTX64.EFI")
        iso.add_eltorito("/BOOTMGR;1", bootcatfile="/BOOT.CAT;1",
                         boot_info_table=True, platform_id=0,
                         media_name="noemul", boot_load_seg=0)
        iso.add_eltorito("/EFI/BOOT/BOOTX64.EFI;1", bootcatfile="/EFIBOOT.CAT;1",
                         platform_id=0xEF, media_name="noemul", efi=True)
        iso.write(out)
        iso.close()

        size = os.path.getsize(out)
        if size < 1000:
            raise RuntimeError("生成的 ISO 大小异常: %d" % size)

        # 读回并检查引导目录
        with open(out, "rb") as f:
            cat_lba = None
            for lba in range(16, 32):
                f.seek(lba * 2048)
                vd = f.read(2048)
                if vd[0] == 0:
                    cat_lba = struct.unpack("<I", vd[0x47:0x4B])[0]
                    break
            if cat_lba is None:
                raise RuntimeError("读回失败：没有引导记录卷描述符")
            f.seek(cat_lba * 2048)
            cat = f.read(2048)
        if cat[0x20] != 0x88:
            raise RuntimeError("BIOS 引导条目不可引导")
        if cat[0x40] not in (0x90, 0x91) or cat[0x41] != 0xEF:
            raise RuntimeError("缺少 UEFI 引导段（platform 0xEF）")
        return "生成并读回 %d 字节，双启动条目正常" % size
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main():
    print("=" * 60)
    print("  FirPE ISO 工具链自检")
    print("=" * 60)
    check("Python 运行时", t_python)
    check("pycdlib 导入", t_import)
    check("生成并读回 ISO", t_build_and_read)
    print("-" * 60)
    if FAIL:
        print("结果：%d 项失败 — %s" % (len(FAIL), "、".join(FAIL)))
        print("请确认 tools\\python 与 tools\\pylib 完整，未被安全软件隔离。")
        return 1
    print("结果：全部通过，本机可以编译 ISO。")
    return 0


if __name__ == "__main__":
    sys.exit(main())