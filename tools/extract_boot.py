# -*- coding: utf-8 -*-
"""从参考 ISO 里提取 El Torito 引导镜像，供 make_iso.py 原样复用。

用法:
    python extract_boot.py <参考ISO> [输出目录]

默认输出到 <脚本目录>/boot/：
    bios_boot.bin   BIOS 引导镜像（etfsboot 风格，通常 8 扇区 / 16KB）
    uefi_boot.bin   UEFI 引导镜像（通常 1 扇区 / 2KB 的 FAT 引导扇区桩）
    boot_meta.json  记录 platform / media / load_seg / 扇区数，便于核对
"""
import io
import json
import os
import struct
import sys
import hashlib

SECTOR = 2048
HERE = os.path.dirname(os.path.abspath(__file__))


def read_at(f, lba, count):
    f.seek(lba * SECTOR)
    return f.read(count * SECTOR)


def find_boot_catalog(f):
    lba = 16
    while lba < 64:
        d = read_at(f, lba, 1)
        if not d:
            break
        t = d[0]
        if t == 0:
            return struct.unpack("<I", d[71:75])[0]
        if t == 255:
            break
        lba += 1
    return None


def parse_entries(cat):
    out = []
    pos = 32  # 跳过 validation entry
    while pos + 32 <= len(cat):
        raw = cat[pos:pos + 32]
        ind = raw[0]
        if ind == 0x00:
            break
        if ind in (0x90, 0x91):
            pos += 32
            continue
        out.append({
            "indicator": ind,
            "media": raw[1],
            "load_seg": struct.unpack("<H", raw[2:4])[0],
            "system_type": raw[4],
            "sector_count": struct.unpack("<H", raw[6:8])[0],
            "load_rba": struct.unpack("<I", raw[8:12])[0],
        })
        pos += 32
    return out


def fat_image_length(img):
    """若引导镜像是一个 FAT 引导扇区（含合法 BPB），按 BPB 算出完整镜像长度。

    Microsoft 的 efisys.bin 就是这样：El Torito catalog 里 sector_count=1，
    但真实镜像是一个完整 FAT12 软盘镜像（如 2.81MB / 5760 个 512 扇区），
    必须整段嵌入，否则固件按 BPB 读后续扇区会读到别的文件而引导失败。
    """
    if len(img) < 64:
        return 0, None
    if img[510:512] != b"\x55\xaa":
        return 0, None
    try:
        bps = struct.unpack("<H", img[11:13])[0]
        spc = img[13]
        resv = struct.unpack("<H", img[14:16])[0]
        nfats = img[16]
        rootent = struct.unpack("<H", img[17:19])[0]
        tot16 = struct.unpack("<H", img[19:21])[0]
        fatsz = struct.unpack("<H", img[22:24])[0]
        tot32 = struct.unpack("<I", img[32:36])[0]
    except struct.error:
        return 0, None
    total = tot16 if tot16 else tot32
    if bps not in (512, 1024, 2048, 4096) or spc == 0 or total == 0:
        return 0, None
    if nfats == 0 or resv == 0 or fatsz == 0:
        return 0, None
    root_sec = (rootent * 32 + bps - 1) // bps
    meta_sec = resv + nfats * fatsz + root_sec
    if total <= meta_sec:
        return 0, None
    length = total * bps
    if length > 64 * 1024 * 1024:
        return 0, None
    return length, {"bps": bps, "spc": spc, "nfats": nfats, "total_sectors": total,
                    "fatsz": fatsz, "rootent": rootent}


def main():
    if len(sys.argv) < 2:
        print("用法: extract_boot.py <参考ISO> [输出目录]")
        return 1
    src = sys.argv[1]
    outdir = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, "boot")
    if not os.path.isdir(outdir):
        os.makedirs(outdir)

    with open(src, "rb") as f:
        cat_lba = find_boot_catalog(f)
        if cat_lba is None:
            print("ERROR: 参考 ISO 没有 El Torito 引导记录")
            return 2
        cat = read_at(f, cat_lba, 1)
        entries = parse_entries(cat)
        if not entries:
            print("ERROR: 引导目录里没有条目")
            return 2

        bios = None
        uefi = None
        loaded = []
        for e in entries:
            img = read_at(f, e["load_rba"], e["sector_count"])
            # FAT 引导扇区桩：按 BPB 扩到完整镜像长度
            real_len, bpb = fat_image_length(img)
            if real_len and real_len > len(img):
                f.seek(e["load_rba"] * SECTOR)
                full = f.read(real_len)
                if len(full) == real_len:
                    img = full
                    e["fat_bpb"] = bpb
                    e["real_sectors"] = (real_len + SECTOR - 1) // SECTOR
            e["md5"] = hashlib.md5(img).hexdigest()
            e["bytes"] = len(img)
            loaded.append((e, img))
            if bios is None and e["system_type"] != 0xEF:
                bios = (e, img)
            elif uefi is None and e["system_type"] == 0xEF:
                uefi = (e, img)

        # 兜底：若没有 system_type=EF，则第二条视为 UEFI（复用已扩展的镜像）
        if uefi is None and len(loaded) > 1:
            uefi = loaded[1]
        if bios is None:
            bios = loaded[0]

        meta = {}
        if bios:
            p = os.path.join(outdir, "bios_boot.bin")
            with open(p, "wb") as o:
                o.write(bios[1])
            meta["bios"] = {
                "file": "bios_boot.bin",
                "sector_count": bios[0].get("real_sectors",
                                             (len(bios[1]) + SECTOR - 1) // SECTOR),
                "bytes": len(bios[1]),
                "media": bios[0]["media"],
                "load_seg": bios[0]["load_seg"],
                "platform_id": 0,
                "md5": hashlib.md5(bios[1]).hexdigest(),
            }
            print("BIOS 引导镜像: %s  %d 字节（%d 个 2048 扇区） md5=%s"
                  % (p, len(bios[1]), meta["bios"]["sector_count"], meta["bios"]["md5"]))
        if uefi:
            p = os.path.join(outdir, "uefi_boot.bin")
            with open(p, "wb") as o:
                o.write(uefi[1])
            meta["uefi"] = {
                "file": "uefi_boot.bin",
                "sector_count": uefi[0].get("real_sectors",
                                             (len(uefi[1]) + SECTOR - 1) // SECTOR),
                "bytes": len(uefi[1]),
                "media": uefi[0]["media"],
                "load_seg": uefi[0]["load_seg"],
                "platform_id": 0xEF,
                "md5": hashlib.md5(uefi[1]).hexdigest(),
            }
            if uefi[0].get("fat_bpb"):
                meta["uefi"]["fat_bpb"] = uefi[0]["fat_bpb"]
            print("UEFI 引导镜像: %s  %d 字节（%d 个 2048 扇区） md5=%s"
                  % (p, len(uefi[1]), meta["uefi"]["sector_count"], meta["uefi"]["md5"]))

        with open(os.path.join(outdir, "boot_meta.json"), "w", encoding="utf-8") as o:
            json.dump(meta, o, ensure_ascii=False, indent=2)
        print("元数据: %s" % os.path.join(outdir, "boot_meta.json"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
