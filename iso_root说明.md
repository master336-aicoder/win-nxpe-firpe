# iso_root 说明

这个目录是从 `FirPE-V2.1.1.iso` 里抽取出来的完整文件树，加上工程自定义的
外置目录，用来直接作为打包 ISO 的源。

**有了这个目录，重新打包不需要再挂载任何 ISO。**

## 内容来源

| 来源 | 内容 | 文件数 |
| --- | --- | --- |
| `FirPE-V2.1.1.iso` 根目录全量抽取 | `BOOTMGR`、`BOOTMGR.EFI`、`GRLDR`、`VENTOY.DAT`、`boot\`、`EFI\` | 49 |
| 工程 `dist\FirPE\` | 自定义外置目录（config.ini、Tools.toml、Hooks 等） | 8 |
| 合计 | | 57 |

合计 1,162.8 MB。

## 关键文件

```
iso_root\
├─ BOOTMGR                 BIOS 引导管理器
├─ BOOTMGR.EFI             UEFI 引导管理器
├─ GRLDR                   GRUB 引导器
├─ VENTOY.DAT              Ventoy 兼容数据
├─ boot\
│  ├─ 11PEX64.WIM          Win11PE 内核 752MB（索引1=网络版，索引2=无网络版）
│  ├─ 03PE.WIM             2003 PE 内核 81MB
│  ├─ BCD / BOOT.SDI       启动配置与内存盘
│  └─ drivers\             外置驱动目录（放 *.7z 自动加载）
├─ EFI\
│  └─ BOOT\BOOTX64.EFI     UEFI 启动入口
└─ FirPE\                  ★ 外置工具目录（工程自定义）
   ├─ config.ini
   ├─ Tools\Tools.toml
   ├─ Hooks\afterDesktop.cmd
   └─ Startup\ System\ Resource\
```

## 用法

在工程根目录双击 `一键编译ISO.bat`，不带参数时就会用这个目录当源：

```
一键编译ISO.bat
```

等价于：

```
一键编译ISO.bat D:\cework\winpe\winpe\iso_root
```

## 改内容怎么做

想让 PE 里多带工具、改配置、放驱动，直接改这个目录，然后重新双击 bat
即可，不用再回到原 ISO。

- 加外置工具 → 改 `FirPE\Tools\Tools.toml` 和对应文件
- 改开机提示 / 卷标 → 改 `FirPE\config.ini`
- 加驱动 → 把 `*.7z` 放进 `boot\drivers\`
- 加开机自启脚本 → 放 `FirPE\Startup\` 或 `FirPE\Hooks\afterDesktop.cmd`

## 注意

1. 这个目录必须保留 `bootmgr`、`boot\BCD`、`EFI\BOOT\BOOTX64.EFI`，
   否则 `make_iso.py` 会直接报错退出。
2. 目录里不要放 `System Volume Information`、`$RECYCLE.BIN` 这类系统目录，
   构建脚本会自动跳过，但留着也是垃圾。
3. 如果要用官方原版 ISO 做纯净版，就从 ISO 重新抽一份覆盖这里，
   或者直接把原 ISO 挂载后的盘符作为参数传给 bat。
4. 这一份是从光盘复制出来的，已经清过只读属性；若以后从 ISO 重新抽取，
   记得执行 `attrib -R *.* /S /D`，否则构建时读取正常但无法修改。