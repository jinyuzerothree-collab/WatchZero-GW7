<div align="center">

# WatchZero（零界）

**三星 Galaxy Watch 通用去黄字、四档调度（混合 / 纯省电 / 性能 / 原厂）与无音量键防砖守护一体化模块**

![Platform](https://img.shields.io/badge/Device-Samsung%20Galaxy%20Watch-1428A0?style=flat-square)
![SoC](https://img.shields.io/badge/SoC-Exynos%20W1000%20%2F%20W930%20%2F%20W920-00A4EF?style=flat-square)
![OS](https://img.shields.io/badge/Wear%20OS-Android%2014~16-3DDC84?style=flat-square)
![Root](https://img.shields.io/badge/Support-KernelSU%20%7C%20BakaSU%20%7C%20ReSukiSU%20%7C%20Magisk%20%7C%20APatch-6F42C1?style=flat-square)
![Version](https://img.shields.io/badge/Version-v2.2-orange?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

**作者：雪糕 OVo**

</div>

---

## v2.2 核心特性

1. **通用机内动态去黄字（无需再逐机型适配）**：
   - 不再硬编码 `SM-L300` 或在包内塞入某台机型的固件镜像；刷入包体积直接从 `560 KB` 瘦身至 **`~15 KB`**。
   - 安装时直接在用户手表读取本机原厂 `up_param` 分区 TAR → 自动备份 → 严格校验本机 `letter.jpg` / `logo.jpg` 与警告图的 JPEG 分辨率（`SOF0/SOF1/SOF2` `WxH` 完全一致）→ 保留三星原始 `ustar` 文件头替换警告图 → 写前全量结构与校验和自检 → 写入后 4KB 读回 SHA-256 校验，失败自动回滚。
   - 天然通吃 `SM-L300`、`SM-L305`、`SM-L310`、`SM-L315`、`SM-L3150`、`SM-L705` 等三星 Exynos 手表（分辨率不匹配或非三星 `ustar` 格式自动跳过，绝不硬刷）。
2. **明确零后台常驻 + 新增三档可选调度**：
   - **没有任何后台常驻守护进程**！`post-fs-data.sh` 与 `service.sh` 执行完一次性内核参数写入并落盘日志后立刻退出，不会在后台循环轮询耗电。
   - 新增 **混合模式（先性能开机 → 进桌面省电）**、**纯省电模式**、**性能流畅模式**、**原厂调度（完全不修改任何调度参数）** 四档自由切换。
3. **刷入自选 + 刷后随时免重刷切换**：
   - 刷入时轻触手表屏幕（或按音量键）即可循环选择模式，无操作自动确认默认项（兼容 ADB 静默刷入不卡死）；
   - 刷入后随时可在管理器卡片点 **「操作」按钮（`action.sh`）** 一键切换并查看当前实时状态（**Wear OS 原生系统不含 WebView，推荐直接使用「操作」按钮**）；装有 WebView 的设备也可打开内置 **WebUI** 可视化切换并一键复制诊断日志。

---

## 四档调度模式对比

| 特性 | `hybrid` 混合均衡（默认推荐） | `powersave` 纯省电 | `performance` 性能流畅 | `stock` 原厂调度 |
| :--- | :--- | :--- | :--- | :--- |
| **开机阶段** | CPU `performance` + EMS `sched_boost=1` + MIF 最高频 + 预读 `1024KB` | 不拉满 CPU/MIF，仅零开销基础项 | 同混合模式，全速冲刺开机 | **完全不修改** |
| **日常调速器** | 回落原厂 `energy_aware` | 原厂 `energy_aware` | 回落原厂 `energy_aware` | **完全不修改** |
| **大核最高频** | 恢复硬件上限 | 大核（`>=1.55GHz`）温和限峰至 `<=82%` | 恢复硬件上限 | **完全不修改** |
| **`top-app / foreground` `uclamp_min`** | `8` / `0`（亮屏跟手，熄屏省电） | `1` / `0` | `15` / `5` | **完全不修改** |
| **`background / system-background` `uclamp_max`** | `max` / `max`（避免 2GB ZRAM 满时卡死） | `60` / `max` | `max` / `max` | **完全不修改** |
| **USAP 预热进程池** | 开启（防冷启动卡顿，重启生效） | 关闭 | 开启（重启生效） | **注释保留系统默认** |
| **VM / I/O 策略** | `read_ahead=256KB`、`vfs_cache_pressure=80`、`dirty_bytes=64MB`、`dirty_wb/exp=5s/2s` | `read_ahead=128KB`、`dirty_wb/exp=5s/2s`、`stat_interval=15` | `read_ahead=256KB`、`vfs_cache_pressure=60`、`dirty_bytes=64MB`、`dirty_wb/exp=5s/2s` | **完全不修改** |
| **过渡动画** | 首次安装 `0.5x` | 首次安装 `0.5x` | 首次安装 `0.5x` | **完全不修改** |
| **后台常驻进程** | **0** | **0** | **0** | **0** |

> 公共项：跳过三星 QMG 开机动画（`debug.sf.nobootanimation=1`）、`vm.page-cluster=0`、块设备 `iostats=0`/`add_random=0`、首次安装 `0.5x` 动画及核心 UI `speed-profile` 预编译。

---

## 无音量键三层防砖自救守护

部署于 `/data/adb/post-fs-data.d/00_watchzero_antibrick.sh`，先于全部第三方模块执行：

1. **实体键连按救砖**：开机出现 `SAMSUNG` 标志后，早期 `post-fs-data` 2 秒监听窗口内**连续短按「下键（返回键）」或任意物理键 ≥ 2 次**，立即禁用除本模块和元模块（如 `magic_mount_rs`）外的全部第三方模块，清空 `modules_update` 并自动重启。
2. **强重启 2 次自动自救**：每次开机失败计数 `+1`（进桌面自动清零）。若刷入坏模块卡开机，只需**长按上下键强行重启 2 次**，第 3 次开机自动禁用全部坏模块并重启复活。
3. **卡开机 110 秒超时自救**：开机超过 `110` 秒仍未完成 `sys.boot_completed=1`，自动禁用全部第三方非元模块并重启自救。

---

## 安装、切换与卸载

### 1. 安装
- **管理器直刷**：在 [Releases](../../releases) 下载 `WatchZero-GW7-v2.2.zip`，于 KernelSU / BakaSU / ReSukiSU / Magisk / APatch 本地安装并重启。
- **ADB 一键刷入**：
  ```powershell
  .\scripts\install_adb.ps1 -Target 192.168.x.x:<端口>
  ```
- 从旧版 `v1.x`（`gw7_fastboot_smooth` 或 `watchzero_gw7`）升级时，直接覆盖刷入即可，自动保留原厂 `up_param` 备份。

### 2. 免重刷切换模式
- **方式 A**：刷入过程中 6 秒内轻触屏幕（或按音量键）循环选择。
- **方式 B（手表端推荐）**：在管理器模块卡片点击 **「操作」按钮** 一键循环切换并查看实时参数（无需 WebView）。
- **方式 C（仅限已安装 WebView 的设备）**：在 KernelSU / BakaSU / ReSukiSU 打开本模块 **WebUI** 可视化切换并一键复制诊断日志。
> **提示**：三星 Galaxy Watch 7 原生 Wear OS 精简掉了 Android System WebView，因此所有模块的 WebUI 默认都无法打开，手表端请直接使用「操作」按钮切换。
- 注：日常调度参数即时生效；USAP 开关与开机冲刺策略于下次重启生效。

### 3. 日志与反馈
```bash
adb shell su -c "cat /data/adb/watchzero_boot.log"
adb shell su -c "cat /data/adb/watchzero_antibrick.log"
```
**反馈 Bug 请务必附带：机型、系统版本、Root 框架版本、可复现步骤以及上述日志。**

### 4. 无痕卸载
在管理器中直接卸载并重启，自动还原 `1.0` 动画缩放、按需恢复原厂 `up_param` 备份，并清理配置、守护脚本与日志。

---

## 从源码构建与本地测试

```bash
# 构建纯通用动态版（推荐，约 15KB）
python3 scripts/build_module.py --src module_src --output dist/WatchZero-GW7-v2.2.zip

# 离线测试通用 up_param 动态引擎（不触碰块设备）
sh module_src/patch_up_param.sh --test-file stock_up_param.bin patched_up_param.bin
```

---

## 免责声明与许可

- 本项目仅供学习交流与个人设备优化使用；刷机与修改分区存在固有风险，请做好数据备份。
- `sboot.bin` 受硬件 eFuse 签名锁定切勿修改；开机前 4 秒等待可在刚亮起 `SAMSUNG` 标时**双击侧键**跳过。切勿将修改过的未签名 `up_param.bin` 放进 Odin BL 槽强刷。
- 基于 [MIT License](LICENSE) 开源 · Copyright © 2026 **雪糕 OVo**
