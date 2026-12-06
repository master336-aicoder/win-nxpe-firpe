# -*- coding: utf-8 -*-
"""解析 El Torito 引导目录原始字节：VRS(16~) -> boot catalog -> 引导镜像比对"""
import sys
import struct
import hashlib

SECTOR = 2048


def read_at(f, lba, count=1):
    f.seek(lba * SECTOR)
    return f.read(count * SECTOR)


def parse_entry(raw):
    return {
        "indicator": raw[0],
        "media": raw[1],
        "load_seg": struct.unpack("<H", raw[2:4])[0],
        "system_type": raw[4],
        "sector_count": struct.unpack("<H", raw[6:8])[0],
        "load_rba": struct.unpack("<I", raw[8:12])[0],
    }


def dump(path, tag):
    print("=" * 70)
    print("%s : %s" % (tag, path))
    with open(path, "rb") as f:
        # 卷描述符：16 起逐个读，直到终止符 255
        pvd_lba = None
        boot_rec_lba = None
        joliet = None
        lba = 16
        while lba < 64:
            d = read_at(f, lba)
            t = d[0]
            if t == 1 and pvd_lba is None:
                pvd_lba = lba
                ident = d[40:72].decode("latin-1", "replace").strip()
                print("  LBA %-3d 主卷描述符  vol_ident=%s" % (lba, ident))
            elif t == 2 and joliet is None:
                joliet = lba
                esc = d[88:91]
                print("  LBA %-3d 补充卷描述符(Joliet) escape=%s" % (lba, esc.hex()))
            elif t == 0 and boot_rec_lba is None:
                boot_rec_lba = lba
                cat_lba = struct.unpack("<I", d[71:75])[0]
                print("  LBA %-3d 引导记录描述符  boot catalog LBA=%d" % (lba, cat_lba))
            elif t == 255:
                print("  LBA %-3d 卷描述符集结束" % lba)
                break
            lba += 1

        if boot_rec_lba is None:
            print("  没有引导记录描述符 -> 不可引导")
            return

        cat = read_at(f, cat_lba, 1)
        val = cat[0:32]
        print("  validation: type=0x%02X platform=0x%02X id=%s"
              % (val[0], val[1], val[4:28].decode("latin-1", "replace").rstrip("\x00 ")))

        idx = 0
        pos = 32
        while pos + 32 <= len(cat):
            raw = cat[pos:pos + 32]
            ind = raw[0]
            if ind == 0x00:
                break
            if ind in (0x90, 0x91):
                n = struct.unpack("<H", raw[2:4])[0]
                print("  -- 段头 0x%02X platform=0x%02X 条目数=%d" % (ind, raw[1], n))
                pos += 32
                continue
            e = parse_entry(raw)
            img = read_at(f, e["load_rba"], e["sector_count"])
            print("  [entry %d] ind=0x%02X media=0x%02X loadseg=0x%04X sys=0x%02X rba=%d sectors=%d bytes=%d"
                  % (idx, e["indicator"], e["media"], e["load_seg"], e["system_type"],
                     e["load_rba"], e["sector_count"], len(img)))
            print("             md5=%s  head=%s" % (hashlib.md5(img).hexdigest(), img[:24].hex()))
            # Windows boot info table 在偏移 8
            bit = img[8:20]
            if bit != b"\x00" * 12:
                p_lba, p_len, p_sum = struct.unpack("<III", bit)
                print("             boot_info_table: pvd_lba=%d pvd_len=%d pvd_sum=%d" % (p_lba, p_len, p_sum))
            idx += 1
            pos += 32


if __name__ == "__main__":
    for i, p in enumerate(sys.argv[1:], 1):
        dump(p, "ISO%d" % i)
