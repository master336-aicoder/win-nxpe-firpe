#!/usr/bin/env python
# -*- coding: utf-8 -*-
r"""
make_iso.py —— FirPE 开源 PE 系统 ISO 构建器

用工程内自带的 pycdlib（tools/pylib）生成可启动 ISO：
  - ISO9660 Level 3 + Joliet + UDF 2.60（三者同时存在，Windows bootmgr 与 PE 都能读）
  - El Torito 双启动：
      BIOS  引导 \BOOTMGR      （no-emulation + boot info table）
      UEFI  引导 \EFI\BOOT\BOOTX64.EFI （platform id 0xEF）

用法：
  python make_iso.py --src I:\ --out D:\cework\winpe\winpe\FirPE-Mod.iso
  python make_iso.py --src <源目录> --out <输出ISO> [--label FIRPE] [--no-udf]

说明：
  --src 可以是 U 盘盘符（如 I:\），也可以是任意已展开的目录树。
  VirtualBox/VMware 的驱动器映射盘符同样可用。
"""

import argparse
import atexit
import io
import json
import os
import shutil
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "pylib"))

try:
    import pycdlib
except ImportError:
    sys.stderr.write("ERROR: 找不到 pycdlib。请确认 tools\\pylib\\pycdlib 存在。\n")
    sys.exit(2)

# 需要跳过的东西：系统卷信息、回收站、Unix 杂项文件
SKIP_DIRS = {"SYSTEM VOLUME INFORMATION", "$RECYCLE.BIN", "RECYCLER", ".TRASHES", "LOST+FOUND"}
SKIP_FILES = {".DS_STORE", "THUMBS.DB", "DESKTOP.INI"}
# 从源 ISO 读取时要额外跳过的：我们自己生成的 El Torito 引导目录文件
SKIP_ISO_FILES = {"BOOT.CAT", "EFIBOOT.CAT", "ETFSBOOT.BIN", "EFIBOOT.BIN"}

# ISO9660 层只允许 A-Z 0-9 _ ，中文名只保留在 Joliet / UDF 层
_COMP_MAP = {}
_USED = {}
USE_UDF = False
USE_JOLIET = True


def _jp(rel):
    """未启用 Joliet 时必须传 None"""
    return nice(rel) if USE_JOLIET else None


def _udfp(rel):
    """未启用 UDF 时必须传 None，否则 pycdlib 拒绝"""
    return nice(rel) if USE_UDF else None


def _d1(name):
    """ISO9660 层只允许一个点：NAME.EXT，其余点转下划线"""
    out = []
    seen_dot = False
    for ch in name.upper():
        if ch == ".":
            if seen_dot:
                out.append("_")
            else:
                out.append(".")
                seen_dot = True
        elif ch == "_" or (ch.isascii() and ch.isalnum()):
            out.append(ch)
        elif ch == "-":
            out.append("_")
        else:
            out.append("_")
    s = "".join(out).strip("_")
    return s if s else "_", "".join(out)


def _component(rel, is_dir):
    """把相对路径映射为合法的 ISO9660 路径分量，同级重名自动加序号"""
    rel = rel.replace("\\", "/")
    key = rel.lower()
    if key in _COMP_MAP:
        return _COMP_MAP[key]
    parts = rel.split("/")
    parent = "/".join(parts[:-1]).lower()
    raw = parts[-1]
    limit = 31 if is_dir else 30
    base, _ = _d1(raw)
    cand = base[:limit]
    used = _USED.setdefault(parent, set())
    i = 1
    while cand.upper() in used:
        suffix = "_%d" % i
        cand = (base[:limit - len(suffix)] + suffix)
        i += 1
    used.add(cand.upper())
    _COMP_MAP[key] = cand
    return cand


def find_rel(files, wanted):
    """在文件列表里按不区分大小写的方式找到真实相对路径"""
    w = wanted.replace("\\", "/").lower()
    for rel in files:
        if rel.replace("\\", "/").lower() == w:
            return rel
    raise SystemExit("ERROR: 源目录中找不到 %s" % wanted)


def iso_name(relpath, is_dir):
    """ISO9660 完整路径：目录不带版本号，文件带 ;1"""
    rel = relpath.replace("\\", "/")
    parts = rel.split("/")
    comps = []
    for idx in range(len(parts)):
        sub = "/".join(parts[:idx + 1])
        comps.append(_component(sub, is_dir and idx == len(parts) - 1))
    path = "/" + "/".join(comps)
    return path + "/" if is_dir else path + ";1"


def nice(path):
    path = path.replace("\\", "/")
    return "/" + path


def extract_iso(iso_path, dest):
    """把源 ISO 的内容展开到 dest，返回 (文件数, 字节数)。

    不需要挂载：直接用 pycdlib 读镜像内的文件系统。
    优先用 UDF（完整保留大小写与长文件名），其次 Joliet，最后 ISO9660。
    """
    if not os.path.isfile(iso_path):
        raise SystemExit("ERROR: 源 ISO 不存在: %s" % iso_path)

    src_iso = pycdlib.PyCdlib()
    try:
        src_iso.open(iso_path)
    except Exception as exc:
        raise SystemExit("ERROR: 无法打开 ISO %s: %s" % (iso_path, exc))

    try:
        if src_iso.has_udf():
            key, layer = "udf_path", "UDF"
        elif src_iso.has_joliet():
            key, layer = "joliet_path", "Joliet"
        else:
            key, layer = "iso_path", "ISO9660"
        print("源 ISO 文件系统层: %s" % layer)

        count, total = 0, 0
        for dirpath, dirnames, filenames in src_iso.walk(**{key: "/"}):
            rel = dirpath.strip("/")
            parts = [p for p in rel.split("/") if p]
            if any(p.upper() in SKIP_DIRS for p in parts):
                continue
            os.makedirs(os.path.join(dest, *parts) if parts else dest, exist_ok=True)
            for fn in filenames:
                clean = fn.split(";")[0]
                if clean.upper() in SKIP_FILES or clean.upper() in SKIP_ISO_FILES:
                    continue
                inner = dirpath.rstrip("/") + "/" + fn
                out_path = os.path.join(dest, *(parts + [clean])) if parts else os.path.join(dest, clean)
                try:
                    with open(out_path, "wb") as fh:
                        src_iso.get_file_from_iso_fp(fh, **{key: inner})
                except Exception as exc:
                    sys.stderr.write("WARN 跳过 %s: %s\n" % (clean, exc))
                    continue
                count += 1
                total += os.path.getsize(out_path)
        return count, total
    finally:
        try:
            src_iso.close()
        except Exception:
            pass


def _iso_has_dir(dirs, name):
    """判断顶层是否已存在同名目录（不区分大小写）"""
    for rel in dirs:
        if rel.replace("\\", "/").split("/")[0].upper() == name.upper():
            return True
    return False


def collect(src):
    """递归收集 (目录列表, 文件列表)，保持稳定顺序"""
    dirs, files = [], []
    src = os.path.abspath(src)
    for root, dnames, fnames in os.walk(src):
        rel_root = os.path.relpath(root, src)
        if rel_root == ".":
            rel_root = ""
        dnames[:] = sorted(d for d in dnames if d.upper() not in SKIP_DIRS)
        for d in dnames:
            dirs.append(os.path.join(rel_root, d) if rel_root else d)
        for f in sorted(fnames):
            if f.upper() in SKIP_FILES:
                continue
            files.append(os.path.join(rel_root, f) if rel_root else f)
    return dirs, files


def add_dirs(iso, dirs):
    for rel in dirs:
        iso.add_directory(iso_path=iso_name(rel, True), joliet_path=_jp(rel), udf_path=_udfp(rel))


def add_files(iso, files, src, total):
    done, bytes_done, t0 = 0, 0, time.time()
    for rel in files:
        full = os.path.join(src, rel)
        size = os.path.getsize(full)
        try:
            iso.add_file(full, iso_path=iso_name(rel, False), joliet_path=_jp(rel), udf_path=_udfp(rel))
        except Exception as exc:
            sys.stderr.write("WARN 跳过 %s: %s\n" % (rel, exc))
            continue
        done += 1
        bytes_done += size
        if done % 50 == 0 or done == total:
            el = time.time() - t0
            rate = bytes_done / el / 1048576 if el > 0 else 0
            sys.stdout.write("  已写入 %d/%d 个文件  %.0f MB  %.1f MB/s\n"
                             % (done, total, bytes_done / 1048576.0, rate))
            sys.stdout.flush()


def main():
    ap = argparse.ArgumentParser(
        description="FirPE 开源 PE 系统 ISO 构建器",
        epilog="--src 与 --src-iso 二选一；--src-iso 直接读镜像，不需要挂载。",
    )
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--src", help="源目录或盘符，如 I:\\ 或 D:\\iso_root")
    g.add_argument("--src-iso", help="源 ISO 镜像路径（无需挂载）")
    ap.add_argument("--out", required=True, help="输出 ISO 路径")
    ap.add_argument("--label", default="FIRPE", help="卷标，默认 FIRPE")
    ap.add_argument("--udf", action="store_true", help="额外写 UDF 2.60 层（默认不写，与官方 ISO 保持一致）")
    ap.add_argument("--no-joliet", action="store_true", help="不写 Joliet 层（只保留纯 ISO9660，与官方 ISO 完全一致；长文件名与中文名会丢失）")
    ap.add_argument("--no-udf", action="store_true", help="（已过时，默认即不写 UDF）")
    ap.add_argument("--keep-temp", action="store_true", help="保留从 ISO 展开的临时目录，便于排查")
    ap.add_argument("--extra-dir", action="append", metavar="DIR",
                    help="从 ISO 打包时额外叠加的目录（可多次），如工程的 dist\\FirPE")
    args = ap.parse_args()

    tmp_dir = None
    if args.src_iso:
        src_iso = os.path.abspath(args.src_iso)
        if not os.path.isfile(src_iso):
            sys.stderr.write("ERROR: 源 ISO 不存在: %s\n" % src_iso)
            return 2
        need_mb = os.path.getsize(src_iso) / 1048576.0 * 2 + 100
        out_parent = os.path.dirname(os.path.abspath(args.out)) or "."
        free_mb = shutil.disk_usage(out_parent).free / 1048576.0
        if free_mb < need_mb:
            sys.stderr.write("ERROR: 磁盘空间不足，预计需要 %.0f MB，可用 %.0f MB\n" % (need_mb, free_mb))
            return 2
        print("源 ISO : %s (%.1f MB)" % (src_iso, os.path.getsize(src_iso) / 1048576.0))
        print("从镜像内展开文件（无需挂载，约 1-3 分钟）...")
        tmp_dir = tempfile.mkdtemp(prefix="firpe_src_")
        if args.keep_temp:
            print("临时目录: %s（--keep-temp，不会自动删除）" % tmp_dir)
        else:
            atexit.register(shutil.rmtree, tmp_dir, True)
        n, b = extract_iso(src_iso, tmp_dir)
        print("展开完成: %d 个文件，%.1f MB" % (n, b / 1048576.0))
        for extra in (args.extra_dir or []):
            extra = os.path.abspath(extra)
            if not os.path.isdir(extra):
                sys.stderr.write("WARN 叠加目录不存在，已跳过: %s\n" % extra)
                continue
            base = os.path.basename(os.path.normpath(extra))
            dst = os.path.join(tmp_dir, base)
            shutil.copytree(extra, dst, dirs_exist_ok=True)
            print("叠加自定义目录: %s -> \\%s" % (extra, base))
        src = tmp_dir
    else:
        src = os.path.abspath(args.src)

    if not os.path.isdir(src):
        sys.stderr.write("ERROR: 源目录不存在: %s\n" % src)
        return 2
    for need in ("bootmgr", os.path.join("boot", "BCD"), os.path.join("EFI", "BOOT", "BOOTX64.EFI")):
        if not os.path.exists(os.path.join(src, need)):
            sys.stderr.write("ERROR: 源内容缺少引导文件 %s\n" % need)
            return 2

    out = os.path.abspath(args.out)
    out_dir = os.path.dirname(out)
    if out_dir and not os.path.isdir(out_dir):
        try:
            os.makedirs(out_dir)
        except OSError as exc:
            sys.stderr.write("ERROR: 无法创建输出目录 %s (%s)\n" % (out_dir, exc))
            return 2
    if not os.access(out_dir or ".", os.W_OK):
        sys.stderr.write("ERROR: 输出目录不可写 %s\n" % (out_dir or "."))
        return 2
    if os.path.exists(out):
        try:
            os.remove(out)
        except OSError as exc:
            sys.stderr.write("ERROR: 无法覆盖已有文件 %s\n" % out)
            sys.stderr.write("       该 ISO 可能正在被挂载或占用，请先卸载/关闭后重试。\n")
            sys.stderr.write("       详情: %s\n" % exc)
            return 2

    dirs, files = collect(src)
    if not files:
        sys.stderr.write("ERROR: 源目录里没有任何文件: %s\n" % src)
        return 2
    print("源目录 : %s" % src)
    print("输出   : %s" % out)
    print("目录 %d 个，文件 %d 个" % (len(dirs), len(files)))

    global USE_UDF, USE_JOLIET
    iso = pycdlib.PyCdlib()
    use_udf = bool(args.udf) and not bool(args.no_udf)
    use_joliet = not bool(args.no_joliet)
    USE_UDF = use_udf
    USE_JOLIET = use_joliet
    layers = "ISO9660 L3" + (" + Joliet" if use_joliet else "") + (" + UDF 2.60" if use_udf else "")
    print("创建文件系统：%s" % layers)
    iso.new(interchange_level=3, joliet=(3 if use_joliet else None),
            udf=("2.60" if use_udf else None), vol_ident=args.label)

    print("写入目录树 ...")
    add_dirs(iso, dirs)
    print("写入文件 ...")
    add_files(iso, files, src, len(files))

    print("写入 El Torito 双启动信息 ...")
    boot_dir = os.path.join(HERE, "boot")
    bios_img = os.path.join(boot_dir, "bios_boot.bin")
    uefi_img = os.path.join(boot_dir, "uefi_boot.bin")
    bios_sectors, uefi_sectors = 8, 1
    meta_path = os.path.join(boot_dir, "boot_meta.json")
    if os.path.isfile(meta_path):
        try:
            with io.open(meta_path, "r", encoding="utf-8") as mf:
                meta = json.load(mf)
            bios_sectors = int(meta.get("bios", {}).get("sector_count", bios_sectors))
            uefi_sectors = int(meta.get("uefi", {}).get("sector_count", uefi_sectors))
        except Exception:
            pass

    if os.path.isfile(bios_img) and os.path.isfile(uefi_img):
        # 和官方镜像一致：BIOS 用 etfsboot 引导器，UEFI 用 FAT 引导扇区桩
        if not _iso_has_dir(files, "BOOT"):
            iso.add_directory(iso_path="/BOOT", joliet_path=_jp("BOOT"), udf_path=_udfp("BOOT"))
        iso.add_file(bios_img, iso_path="/BOOT/ETFSBOOT.BIN;1",
                     joliet_path=_jp("BOOT/ETFSBOOT.BIN"), udf_path=_udfp("BOOT/ETFSBOOT.BIN"))
        iso.add_file(uefi_img, iso_path="/BOOT/EFIBOOT.BIN;1",
                     joliet_path=_jp("BOOT/EFIBOOT.BIN"), udf_path=_udfp("BOOT/EFIBOOT.BIN"))
        print("  BIOS 引导镜像: %s（%d 扇区）" % (os.path.basename(bios_img), bios_sectors))
        print("  UEFI 引导镜像: %s（%d 扇区）" % (os.path.basename(uefi_img), uefi_sectors))
        iso.add_eltorito("/BOOT/ETFSBOOT.BIN;1",
                         bootcatfile="/BOOT.CAT;1",
                         boot_load_size=bios_sectors,
                         boot_info_table=False,
                         platform_id=0,
                         media_name="noemul",
                         boot_load_seg=0)
        iso.add_eltorito("/BOOT/EFIBOOT.BIN;1",
                         bootcatfile="/EFIBOOT.CAT;1",
                         boot_load_size=uefi_sectors,
                         platform_id=0xEF,
                         media_name="noemul",
                         efi=True)
    else:
        # 没有官方引导镜像时退回到直接拿 bootmgr / BOOTX64.EFI 当引导镜像（兼容旧行为）
        print("  警告: 缺少 tools\\boot\\bios_boot.bin 或 uefi_boot.bin，退回兼容模式")
        print("        建议执行 python tools\\extract_boot.py <官方ISO> 重新生成")
        iso.add_eltorito(iso_name(find_rel(files, "bootmgr"), False),
                         bootcatfile="/BOOT.CAT;1",
                         boot_info_table=True,
                         platform_id=0,
                         media_name="noemul",
                         boot_load_seg=0)
        iso.add_eltorito(iso_name(find_rel(files, "EFI/BOOT/BOOTX64.EFI"), False),
                         bootcatfile="/EFIBOOT.CAT;1",
                         platform_id=0xEF,
                         media_name="noemul",
                         efi=True)

    print("生成镜像（体积较大，请耐心等待）...")
    try:
        iso.write(out)
    except OSError as exc:
        sys.stderr.write("ERROR: 写入 ISO 失败: %s\n" % exc)
        sys.stderr.write("       请确认磁盘剩余空间充足，且输出文件未被占用。\n")
        return 2
    finally:
        try:
            iso.close()
        except Exception:
            pass

    size = os.path.getsize(out)
    print("完成: %s  (%.1f MB)" % (out, size / 1048576.0))
    if size < 500 * 1048576:
        print("提示: 镜像小于 500MB，请确认源目录是否完整（如为测试用途可忽略）。")
    return 0


if __name__ == "__main__":
    sys.exit(main())