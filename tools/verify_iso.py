#!/usr/bin/env python
# -*- coding: utf-8 -*-
r"""
verify_iso.py —— 校验生成的 ISO 是否具备 BIOS + UEFI 双启动

用法：
  python verify_iso.py <iso文件> [源目录]

检查项：
  1. 卷标、ISO9660 / Joliet / UDF 三种文件系统
  2. 根目录关键文件（BOOTMGR、BOOT、EFI）
  3. El Torito 引导目录：validation entry、BIOS 初始条目、UEFI 段（platform 0xEF）
  4. 可选：与源目录逐文件比对大小
"""

import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "pylib"))

try:
    import pycdlib
except ImportError:
    sys.stderr.write("ERROR: 找不到 pycdlib（tools\\pylib）\n")
    sys.exit(2)

SECTOR = 2048
SKIP_DIRS = {"SYSTEM VOLUME INFORMATION", "$RECYCLE.BIN", "RECYCLER", "LOST+FOUND"}
SKIP_FILES = {".DS_STORE", "THUMBS.DB", "DESKTOP.INI", "BOOT.CAT", "EFIBOOT.CAT"}


def count_dir(path):
    """统计目录下有效文件数与总字节"""
    n, total = 0, 0
    for root, dn, fn in os.walk(path):
        dn[:] = [d for d in dn if d.upper() not in SKIP_DIRS]
        for name in fn:
            if name.upper() in SKIP_FILES:
                continue
            n += 1
            total += os.path.getsize(os.path.join(root, name))
    return n, total


def _layer_key(iso):
    if iso.has_udf():
        return "udf_path"
    if iso.has_joliet():
        return "joliet_path"
    return "iso_path"


def count_iso(path):
    """统计 ISO 内有效文件数与总字节（排除引导目录文件）"""
    iso = pycdlib.PyCdlib()
    iso.open(path)
    try:
        key = _layer_key(iso)
        n, total = 0, 0
        for dirpath, dirnames, filenames in iso.walk(**{key: "/"}):
            parts = [p for p in dirpath.strip("/").split("/") if p]
            if any(p.upper() in SKIP_DIRS for p in parts):
                continue
            for fn in filenames:
                clean = fn.split(";")[0]
                if clean.upper() in SKIP_FILES:
                    continue
                inner = dirpath.rstrip("/") + "/" + fn
                try:
                    rec = iso.get_record(**{key: inner})
                except Exception:
                    continue
                n += 1
                total += rec.get_data_length()
        return n, total
    finally:
        iso.close()


def read_catalog(path):
    """返回 (validation_platform, initial_entry_dict, sections_list)"""
    with open(path, "rb") as f:
        for lba in range(16, 32):
            f.seek(lba * SECTOR)
            vd = f.read(SECTOR)
            if vd[0] == 0:
                cat_lba = struct.unpack("<I", vd[0x47:0x4B])[0]
                break
        else:
            raise SystemExit("ERROR: 找不到引导记录卷描述符（不是可引导 ISO）")
        f.seek(cat_lba * SECTOR)
        cat = f.read(SECTOR)

    val_platform = cat[1]

    def entry(off):
        return {
            "boot": cat[off],
            "media": cat[off + 1],
            "sys": cat[off + 4],
            "sectors": struct.unpack("<H", cat[off + 6:off + 8])[0],
            "rba": struct.unpack("<I", cat[off + 8:off + 12])[0],
            "bootable": cat[off] == 0x88,
        }

    initial = entry(0x20)
    sections = []
    off = 0x40
    while off + 0x20 <= len(cat) and cat[off] in (0x90, 0x91):
        n = struct.unpack("<H", cat[off + 2:off + 4])[0]
        platform = cat[off + 1]
        items = []
        for i in range(n):
            e = off + 0x20 + i * 0x20
            if e + 0x20 > len(cat):
                break
            items.append(entry(e))
        sections.append({"platform": platform, "entries": items})
        off += 0x20 + n * 0x20
    return val_platform, initial, sections


def main():
    if len(sys.argv) < 2:
        sys.stderr.write("用法: python verify_iso.py <iso文件> [源目录]\n")
        return 2
    path = os.path.abspath(sys.argv[1])
    if not os.path.isfile(path):
        sys.stderr.write("ERROR: 文件不存在 %s\n" % path)
        return 2

    ok = True
    iso = pycdlib.PyCdlib()
    iso.open(path)
    print("卷标        : %s" % iso.pvd.volume_identifier.decode(errors="replace").strip())
    print("Joliet      : %s" % ("有" if iso.has_joliet() else "无"))
    print("UDF         : %s" % ("有" if iso.has_udf() else "无"))

    names = set()
    for child in iso.list_children(iso_path="/"):
        if child is None or child.is_dot() or child.is_dotdot():
            continue
        names.add(child.file_identifier().decode(errors="replace").split(";")[0].upper())
    print("根目录      : %s" % ", ".join(sorted(names)))
    for need in ("BOOTMGR", "BOOT", "EFI"):
        if need not in names:
            print("  [失败] 缺少 %s" % need)
            ok = False
    iso.close()

    print("--- El Torito 引导目录 ---")
    val_platform, initial, sections = read_catalog(path)
    print("  validation platform = 0x%02X" % val_platform)
    print("  BIOS 初始条目: media=0x%02X 扇区=%d RBA=%d 可引导=%s"
          % (initial["media"], initial["sectors"], initial["rba"], initial["bootable"]))
    if val_platform != 0:
        print("  [警告] validation platform 不是 0（x86），BIOS 启动可能受影响")

    has_uefi = False
    for sec in sections:
        kind = "UEFI" if sec["platform"] == 0xEF else ("BIOS" if sec["platform"] == 0 else "其他")
        for e in sec["entries"]:
            print("  %s 段: platform=0x%02X media=0x%02X 扇区=%d RBA=%d 可引导=%s"
                  % (kind, sec["platform"], e["media"], e["sectors"], e["rba"], e["bootable"]))
        if sec["platform"] == 0xEF:
            has_uefi = True

    if not initial["bootable"]:
        print("  [失败] BIOS 初始条目不可引导")
        ok = False
    if not has_uefi:
        print("  [失败] 缺少 UEFI 引导段（platform 0xEF）")
        ok = False

    if len(sys.argv) > 2:
        src = os.path.abspath(sys.argv[2])
        print("--- 与源比对 ---")

        if src.lower().endswith(".iso"):
            # 源是 ISO 镜像：两边都按镜像内容统计（含 UDF/Joliet 层选择）
            n_src, b_src = count_iso(src)
            print("  源 ISO   %d 个文件，%d 字节" % (n_src, b_src))
            for ed in sys.argv[3:]:
                ed = os.path.abspath(ed)
                if not os.path.isdir(ed):
                    print("  [警告] 叠加目录不存在，跳过: %s" % ed)
                    continue
                n2, b2 = count_dir(ed)
                n_src += n2
                b_src += b2
                print("  叠加目录 %s: %d 个文件，%d 字节" % (os.path.basename(os.path.normpath(ed)), n2, b2))
            n_out, b_out = count_iso(path)
            print("  输出 ISO %d 个文件，%d 字节" % (n_out, b_out))
            if n_src != n_out:
                print("  [失败] 文件数不一致")
                ok = False
            if b_src != b_out:
                print("  [失败] 字节数不一致（差 %d 字节）" % (b_src - b_out))
                ok = False
        elif os.path.isdir(src):
            skip_dirs = SKIP_DIRS
            total_src = total_iso = 0
            n_files = 0
            pairs = []
            for root, dn, fn in os.walk(src):
                dn[:] = [d for d in dn if d.upper() not in skip_dirs]
                for name in fn:
                    full = os.path.join(root, name)
                    rel = os.path.relpath(full, src).replace("\\", "/")
                    pairs.append((rel, os.path.getsize(full)))
                    total_src += os.path.getsize(full)
                    n_files += 1
            iso2 = pycdlib.PyCdlib()
            iso2.open(path)
            for rel, size in pairs:
                rec = None
                for kwargs in ({"joliet_path": "/" + rel}, {"udf_path": "/" + rel}):
                    try:
                        rec = iso2.get_record(**kwargs)
                        break
                    except Exception:
                        continue
                if rec is None:
                    print("  [失败] ISO 内缺少 %s" % rel)
                    ok = False
                else:
                    total_iso += rec.get_data_length()
                    if rec.get_data_length() != size:
                        print("  [失败] 大小不符 %s（源 %d / ISO %d）" % (rel, size, rec.get_data_length()))
                        ok = False
            iso2.close()
            print("  源文件 %d 个，%d 字节" % (n_files, total_src))
            print("  ISO  内累计  %d 字节" % total_iso)
            if total_src != total_iso:
                print("  [失败] 字节数不一致")
                ok = False
        else:
            print("  [警告] 源不是目录也不是 .iso，跳过比对")

    print("--- 结果 ---")
    print("镜像大小    : %.1f MB" % (os.path.getsize(path) / 1048576.0))
    print("整体        : %s" % ("通过" if ok else "不通过"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())