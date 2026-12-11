# NexPE —— 基于 FirPE 的开源 PE 维护系统

以 FirPE V2.1.1 为基座，做成可 UEFI / BIOS 双启动的 WinPE 维护盘，并附带一套纯 Python 的 ISO 打包工具链与图形工具箱。全流程不需要 Windows ADK、不需要 oscdimg、不需要联网。

> 本项目修改自 [FirPE](https://firpe.cn)，遵循 MPL 2.0 发布。

## 能做什么

1. 用官方 FirPE ISO 或已展开的 `iso_root` 目录，一条命令重新打包出可启动 ISO。
2. 图形界面完成四件事：编译 ISO、校验 ISO、导入工具/驱动、写入 U 盘。
3. 产物与官方 ISO 的 El Torito 引导结构逐字节对齐，VMware 下 BIOS 与 UEFI 均实测可进桌面。
4. 外置工具与驱动放在 U 盘 `FirPE\` 目录，改完即生效，不用重做盘。

## 目录结构

```
winpe\
├─ 一键编译ISO.bat        命令行一键编译（支持官方 ISO / iso_root 两种来源）
├─ NexPE工具箱.bat        图形界面入口
├─ NexPE工具.ps1          WinForms 工具箱（四个功能页）
├─ iso\                   官方 FirPE-V2.1.1.iso 放这里（不进仓库）
├─ iso_root\              已展开的 PE 文件树（不进仓库）
├─ output\                编译产物 ISO（不进仓库）
├─ dist\FirPE\            自定义外置目录，编译时自动叠加
├─ tools\
│  ├─ make_iso.py         ISO 构建器
│  ├─ verify_iso.py       ISO 校验器
│  ├─ extract_boot.py     从参考 ISO 提取 El Torito 引导镜像
│  ├─ dump_eltorito.py    引导目录解析工具（排查用）
│  ├─ selftest.py         工具链自检
│  ├─ write_usb.ps1       写盘引擎
│  ├─ boot\               提取出的引导镜像与元数据
│  ├─ pylib\              pycdlib 1.22.0
│  └─ python\             便携 Python 3.12.10（不进仓库，见 Release）
├─ PE系统成品说明.md       完整使用与原理说明（十三章）
└─ iso_root说明.md        iso_root 目录说明
```

## 快速开始

### 1. 准备工具链

`tools\python` 体积约 61MB，未纳入仓库。从 Release 下载 `FirPE-ISO工具链.zip`，把 `python` 与 `pylib` 解到 `tools\` 下；或者直接使用本机已安装的 Python 3.8+ 并 `pip install pycdlib`。

自检：

```
tools\python\python.exe -E -s tools\selftest.py
```

### 2. 编译 ISO

方式一，用官方 ISO（不用挂载）：

```
一键编译ISO.bat D:\downloads\FirPE-V2.1.1.iso
```

方式二，用已展开的 `iso_root`：

```
一键编译ISO.bat
```

方式三，图形界面：

```
NexPE工具箱.bat
```

### 3. 写入 U 盘

图形界面「写入 U 盘」页，或命令行：

```
powershell -ExecutionPolicy Bypass -File tools\write_usb.ps1 -IsoPath output\xxx.iso -DiskNumber 3
```

需要管理员权限，会清空整个目标磁盘。启动分区默认 30GB FAT32，其余空间保留未分配。

## 关键实现说明

**引导镜像必须完整嵌入。** 官方 FirPE ISO 的 UEFI 引导项在 El Torito catalog 里写的是 `sectors=1`，但它指向的是一整个 2.81MB 的 FAT12 软盘镜像（BPB 声明 `total_sectors=5760`，即 1440 个 2048 字节扇区）。只嵌入 1 个扇区时，UEFI 固件按 BPB 读后续扇区会读到别的文件数据，从而判定光盘不可引导，卡在 EFI Boot Manager。BIOS 侧同理：引导镜像应是 8 扇区 16KB 的 `etfsboot` 小加载器，而不是 1.5MB 的 `bootmgr`。

换用其他 FirPE 版本时重新提取一次即可，`make_iso.py` 会自动读取新的元数据：

```
tools\python\python.exe -E -s tools\extract_boot.py <参考ISO>
```

详细原理见 [PE系统成品说明.md](PE系统成品说明.md) 第十三章。

## 文档

| 文档 | 内容 |
| --- | --- |
| [PE系统成品说明.md](PE系统成品说明.md) | 成品位置、目录结构、四种用法、重新打包、可移植编译、图形工具箱、引导修复原理 |
| [iso_root说明.md](iso_root说明.md) | iso_root 目录来源、关键文件、如何改内容 |
| [基于FirPE制作开源PE系统技术路线.md](基于FirPE制作开源PE系统技术路线.md) | 技术路线与方案选型 |
| [tools\README.txt](tools/README.txt) | 工具链目录说明与故障排查 |

## 许可

1. 本项目脚本与配置以 MPL 2.0 发布。
2. 本作品修改自 FirPE（https://firpe.cn），发布时须显著标注「此作品修改自 FirPE」并保留指向 firpe.cn 的链接。
3. 第三方组件：pycdlib（LGPL v2.1）、Python（PSF License）、FirPE 内核（MPL 2.0）。

---

# 关于作者

> 源码猿（master336）—— 一个把「踩过的坑」写成「别人脚下的路」的技术作者。

## 一句话介绍

**源码猿（master336）**，现就职于**某公司**，担任**高级技术架构师 / 产品售前专家**（腾讯云开发者社区认证）。长期深耕 Java 后端与分布式架构，近年将主要精力投向 **AI Agent、大模型私有化部署与工程化落地**，坚持用「能跑通、可复现、讲原理」的标准写每一篇文章。

## 身份与平台

| 平台 | 主页 | 身份 / 荣誉 |
| --- | --- | --- |
| CSDN 博客 | [master336.blog.csdn.net](https://master336.blog.csdn.net) | 人工智能领域**新星创作者**，原力等级 **298**，累计获赞 **461** 次、评论 **86** 条 |
| 腾讯云开发者社区 | [cloud.tencent.com/developer/user/1558800](https://cloud.tencent.com/developer/user/1558800) | 认证作者 · 某公司｜高级技术架构师、产品售前专家 |

## 技术视野

作者的写作版图横跨「从底层到应用、从传统工程到 AI 原生」的完整链路：

- **后端与架构**：Java、Spring / SpringBoot / SpringCloud、微服务架构、Maven
- **数据与存储**：MySQL、Redis、PostgreSQL、Greenplum、GaussDB、ETL 与大数据处理
- **运维与基础设施**：Linux、Nginx、操作系统、网络协议（TCP/UDP、HTTP/HTTPS、OSI 七层模型）、RabbitMQ
- **前端与客户端**：JavaScript、CSS、Vue.js、HTML、Android、微信小程序
- **AI 与智能化**：机器学习、NLP、图像处理、数据分析、AIGC
- **AI 工程化（近期主线）**：AI Agent 架构与多智能体协同、Ollama / ComfyUI 私有大模型部署、MCP 协议、Skill 资产化、大模型评测与上下文召回

## 写作风格

不同于「Hello World 式」的速食教程，作者的文章有三个鲜明特点：

1. **讲透原理** —— 不满足于告诉你「怎么做」，更在意解释「为什么这么做」；
2. **给出可落地的工程** —— 完整目录结构、核心代码、硬件选型、避坑清单，拿来就能改；
3. **有数据、有出处** —— 明确区分哪些是实测、哪些是预测、哪些不可横向比较，拒绝拍脑袋结论。

近期在腾讯云开发者社区连续产出《用 CodeArts 把一个自托管云相册真正做完》《Ollama 私有大模型部署与生态配置完全指南》《从零构建 AI Agent：一份写给工程师的深度开发指南》《一次讲透 HTTP 与 HTTPS》等长文，几乎保持日更节奏。

## 联系方式

- CSDN：[https://master336.blog.csdn.net](https://master336.blog.csdn.net)
- 腾讯云开发者社区：[https://cloud.tencent.com/developer/user/1558800](https://cloud.tencent.com/developer/user/1558800)

---

## ☕ 支持作者

看到这里，说明你已经陪我读到了文章的最后。

如果这些文字曾经帮你**少踩一个坑、少熬一个夜、少走一次弯路**，那它就是有价值的。写作这件事，靠的不只是兴趣，还有一台够用的机器、几个付费的实验环境、以及愿意花在查证与实测上的时间。

**你的每一份支持，都会变成下一篇文章里的一个真实实验、一次更深入的拆解。**

> 不用有压力 —— 一杯咖啡的钱，就足够让我开心很久。
> 当然，一个点赞、一条评论、一次转发，同样是最好的鼓励。

### 打赏渠道

<div align="center">

| 微信支付 | 支付宝 |
| :---: | :---: |
| ![微信支付二维码](images/wx.png) | ![支付宝二维码](images/zfb.jpg) |
| *推荐使用微信支付* | *支持信用卡 / 花呗付款* |

</div>

### 不打烊的支持方式

如果不方便打赏，下面这些同样珍贵：

- 👍 **点赞** —— 让更多人看到这篇内容
- ⭐ **收藏** —— 下次要用时能第一时间找到
- 💬 **评论** —— 你的问题常常是下一篇选题的起点
- 🔗 **转发** —— 把有用的东西分享给需要的朋友

感谢每一位读到这里的人。我们下篇文章见。

---

*Made with ❤️ by 源码猿（master336）*
