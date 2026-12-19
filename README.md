<div align="center">

# WatchZero（零界）

**Galaxy Watch 7 (`SM-L300` / Exynos W1000) 一体化极速开机、丝滑调度与无音量键防砖守护模块**

![Platform](https://img.shields.io/badge/Device-Galaxy%20Watch%207%20(SM--L300)-1428A0?style=flat-square)
![SoC](https://img.shields.io/badge/SoC-Exynos%20W1000-00A4EF?style=flat-square)
![OS](https://img.shields.io/badge/Wear%20OS-Android%2016-3DDC84?style=flat-square)
![Root](https://img.shields.io/badge/Support-KernelSU%20%7C%20BakaSU%20%7C%20ReSukiSU%20%7C%20Magisk%20%7C%20APatch-6F42C1?style=flat-square)
![Version](https://img.shields.io/badge/Version-v1.1-orange?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

**作者：雪糕 OVo**

</div>

---

## 「四零」设计理念

- **零黄字警告**：针对 `SM-L300` 自动检测并替换为纯净 `SAMSUNG` Logo 版 `up_param`，彻底告别解锁 BL 后的橙色/黄色警告界面（非 `SM-L300` 自动跳过防砖）。
- **零卡顿掉帧**：针对 Exynos W1000 与 2GB 内存 Wear OS 实效调优，无安慰剂废属性，跳过三星开机动画、加速开机阶段与日常前台响应。
- **零后台常驻**：所有开机满频加速均在系统就绪后自动回落原厂 `energy_aware` 节能策略，脚本记录日志后立即退出，零常驻进程、零待机额外耗电。
- **零变砖风险**：内置专为**无音量键手表**打造的三层防砖自救守护，坏模块卡开机也能靠实体键或强重启一键复活。

---

## 适用环境

| 项目 | 说明 |
| :--- | :--- |
| **目标机型** | Samsung Galaxy Watch 7 40mm（`SM-L300`） |
| **芯片平台** | Exynos W1000（`1×Cortex-A78 1.6GHz + 4×Cortex-A55 1.5GHz`） |
| **系统版本** | Wear OS / Android 16（已在 `L300XXS2BZF4` 验证） |
| **Root 框架** | KernelSU / BakaSU / ReSukiSU / Magisk / APatch |
| **跨机型安全** | 仅 `SM-L300` 且刷机包内含 `payload/up_param_nowarn_logo.bin` 时写入 `up_param`；其他机型自动跳过分区写入，仅启用通用提速与防砖脚本 |

---

## 核心优化明细

### 1. 去黄字警告与跳过开机动画
- 安装时校验当前 `up_param` 分区前 `245 × 4096` 字节 SHA-256：
  - 已匹配纯净无警告 `SAMSUNG` Logo 版（`cafa6da9087834fcb9830ca5976be8f7a4a0455a1b5c6144158df63dca59dd81`）则自动跳过；
  - 若为原厂未修改分区，则先备份至 `/data/adb/gw7_up_param_stock_backup.bin`，写入后读回校验 SHA-256，校验失败立即自动回滚原厂。
- `debug.sf.nobootanimation=1` 通过无修改系统的 `system.prop`（`resetprop`）跳过三星 QMG 开机动画解码，避免 `bootanim` 与 `system_server` 争抢资源。

### 2. Exynos W1000 专项调度与 VM 调优

| 阶段 | 优化项 | 参数 / 策略 |
| :--- | :--- | :--- |
| **早启动 (`post-fs-data.sh`)** | 全核 CPU 临时满频 | 所有 `cpufreq/policy*` 切换至 `performance`（<20ms 同步完成） |
| **早启动 (`post-fs-data.sh`)** | EMS 调度 & LPDDR5 内存总线 | `emstune/sched_boost=1`，MIF 临时锁至最高频（`2.73 GHz`） |
| **早启动 (`post-fs-data.sh`)** | 块设备 I/O 加速 | `mmcblk0`/`sda`/`dm-*` 顺序预读 `1024 KB`，`iostats=0`，`add_random=0` |
| **早启动 (`post-fs-data.sh`)** | ZRAM 防换页抖动 | `vm.page-cluster=0` |
| **就绪后 (`service.sh`)** | 自动恢复原厂节能（65s 兜底） | 进桌面缓冲 5s 后恢复原厂 `energy_aware`（兼容 `schedutil` 微调）、关闭 `sched_boost`、恢复 MIF 最低频 `421 MHz`、预读回调 `256 KB` |
| **日常流畅 (`service.sh`)** | EMS 前台响应增强 | `/sys/kernel/ems/taskgroup/top-app/uclamp_min`：`1` → `12`（仅前台交互生效） |
| **日常流畅 (`service.sh`)** | 字节级 VM 调优 | `dirty_background_bytes=16MB`、`dirty_bytes=64MB`、`vfs_cache_pressure=60`、`stat_interval=10`、`sched_schedstats=0` |
| **日常流畅 (`system.prop`)** | ART / 预热 / 渲染 | 5 核 `dex2oat` 并发、`persist.sys.usap_pool_enabled=true`、`debug.sf.latch_unsignaled=1`、首次安装全局动画 `0.5x` |
| **安装期 (`customize.sh`)** | 核心 UI 预编译 | 自动对 `SystemUI` / 桌面 / 三星健康 / Wear App 执行 `speed-profile` 编译，并异步触发 `bg-dexopt-job` |

---

## 无音量键三层防砖自救守护

手表没有物理音量键，无法使用传统手机的「按住音量下进安全模式」。WatchZero 在 `/data/adb/post-fs-data.d/00_watchzero_antibrick.sh` 部署了先于全部第三方模块执行的守护脚本：

1. **第一层：实体键连按救砖（主动触发）**
   - 开机出现 `SAMSUNG` 标志后，在早期 `post-fs-data` 2 秒监听窗口内**连续短按「下键（返回键）」或任意物理键 ≥ 2 次**，立即禁用除本模块和元模块（如 `magic_mount_rs`）外的全部第三方模块，清空 `modules_update` 队列并自动重启开机。
2. **第二层：强重启 2 次自动自救（计数触发）**
   - 每次开机失败计数 `+1`（进入桌面 `sys.boot_completed=1` 自动清零）。若刷入坏模块卡开机，只需**长按上下键强行重启 2 次**，第 3 次开机自动禁用全部坏模块并重启复活。
3. **第三层：卡开机 110 秒超时自救（无人值守）**
   - 若开机超过 `110` 秒仍未完成 `sys.boot_completed=1`，守护逻辑自动判定为坏模块卡开机，禁用全部第三方非元模块、清空待安装更新队列并重启自救。

> 以上触发记录均会写入 `/data/adb/watchzero_antibrick.log`，方便排查究竟是哪个模块引发了异常。

---

## 安装与使用

### 方式一：管理器直刷（推荐）
1. 前往本仓库 [Releases](../../releases) 下载最新的 `WatchZero-GW7-v1.1.zip`（Release 包已内置校验通过的 `up_param_nowarn_logo.bin`）。
2. 在 **KernelSU / BakaSU / ReSukiSU / Magisk / APatch** 管理器中选择本地安装。
3. 安装完成后重启手表生效。

### 方式二：电脑 ADB 一键刷入
```powershell
.\scripts\install_adb.ps1 -Target 192.168.x.x:<端口>
```

### 从旧版 `gw7_fastboot_smooth` 无缝升级
- 直接刷入 `WatchZero-GW7-v1.1.zip` 即可。
- 安装脚本会自动标记移除旧模块 `gw7_fastboot_smooth` 并清理旧版守护脚本 `/data/adb/post-fs-data.d/00_gw7_antibrick.sh` 与计数器，同时**保留**你原有的 `/data/adb/gw7_up_param_stock_backup.bin` 原厂备份与刷入标记，确保无痕过渡。

### 核验运行日志
```bash
# 查看最近一次开机耗时与 CPU/MIF 回落状态
adb shell su -c "cat /data/adb/watchzero_boot.log"

# 查看防砖自救触发记录（未触发则文件不存在）
adb shell su -c "cat /data/adb/watchzero_antibrick.log"
```

### 保留三星开机动画
若想保留三星开机动画、仅使用其他提速与防砖功能，注释或删除 `/data/adb/modules/watchzero_gw7/system.prop` 中的 `debug.sf.nobootanimation=1` 后重启即可。

### 无痕卸载
在管理器中直接**卸载 WatchZero（零界）并重启**：
- 全局动画缩放自动还原为 `1.0`；
- 若本模块曾写入过 `up_param` 且存在原厂备份，则自动还原原厂 `up_param`；
- 自动清理防砖守护脚本、计数器及新旧日志文件。

---

## 从源码构建

Git 仓库内不含二进制镜像，如需自行打包带 `up_param` 镜像的完整包：

```bash
python3 scripts/build_module.py \
  --src module_src \
  --payload /path/to/up_param_nowarn_logo.bin \
  --output dist/WatchZero-GW7-v1.1.zip
```

若不传 `--payload`，则会打包仅含脚本优化与防砖守护的通用轻量包。打包脚本会自动统一 LF 换行、执行 `sh -n` 语法校验、校验 `payload` 的 SHA-256，并按 Unix 权限写入 ZIP。

---

## 常见问题：`sboot` 4 秒等待说明

- 解锁 Bootloader 后，开机最初约 **4 秒** 的等待写在受硬件 eFuse RSA 签名保护的 `sboot.bin` 中，**切勿修改 `sboot.bin`（必变砖）**。
- **实用技巧**：刚亮起 `SAMSUNG` 标志时**快速双击侧键**，可直接跳过剩余等待进入内核。
- 同样**切勿**将修改过的未签名 `up_param.bin` 放进 Odin 的 BL 槽强刷（Odin 下载模式会校验 `SignerVer03`）；请仅通过本模块或带校验的 root `dd` 方式写入。

---

## 免责声明与许可

- 本项目仅供学习交流与个人设备优化使用，刷机与修改系统分区存在固有风险，请务必确认机型并做好数据备份；因使用本项目造成的任何设备异常或数据损失需自行承担。
- 本项目基于 [MIT License](LICENSE) 开源。
- Copyright © 2026 **雪糕 OVo**
