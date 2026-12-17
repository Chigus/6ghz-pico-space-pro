# PICO Space Pro (B3110) 6GHz Wi-Fi 国家码辅助工具包

用于将国行 **PICO Space Pro（B3110 / swan）** 内存中的 Wi-Fi 国家码临时覆盖为 `US`（或指定 2 位国家码），以解除系统层面的国家码限制。**不刷机、不解锁 Bootloader、不安装永久 `su`**，重启即恢复。

> [!WARNING]
> **重要声明与安全责任（使用前必读）**
> 1. **风险自担（AS IS）**：本工具包仅供个人学习、技术研究与自用设备调试。运行过程需通过临时系统提权写入内存配置，具有概率性并可能引发设备内核异常而自动重启。使用前请保存头显内所有未保存的工作或应用数据；因使用、误用或无法使用本工具造成的任何设备异常、数据丢失或连带损失，均由使用者自行承担。
> 2. **无线电法规合规**：不同国家/地区对 6GHz（UNII-5～UNII-8）频段的开放范围、发射功率及室内外使用有不同法规限制，请务必遵守所在地无线电管理法规。
> 3. **能力边界**：修改国家码**不保证**一定能扫描或连接上 6GHz 网络，实际可用性同时取决于：① 头显硬件支持 6GHz 射频；② 当前固件与驱动支持目标信道；③ 路由器已开启受支持的 6GHz 频段与信道；④ 符合所在地法规。
> 4. **第三方组件**：`platform-tools/` 附带 Google 官方 Windows Android SDK Platform-Tools（未做修改），遵循其 [NOTICE.txt](platform-tools/NOTICE.txt) 中的许可条款。

---

## ⚡ 精简版 · 30 秒速览

### 选哪个文件？
- **首次使用 / 不确定状态 / 系统刚 OTA 升级** → 双击 `6ghz-fresh.bat`（macOS/Linux 跑 `./6ghz-fresh.sh`）
- **此前已部署过、头显重启后快速重开** → 双击 `6ghz-on.bat`（macOS/Linux 跑 `./6ghz-on.sh`）

### 三步使用
1. **准备环境**：Windows 安装 [Git for Windows](https://git-scm.com/downloads)；头显在「开发者选项」开启 **USB 调试**，并保存好未保存的应用数据。
2. **连接授权**：用**可传数据的 USB 线**连接头显与电脑，戴上头显在「允许 USB 调试吗？」弹窗中点 **允许**。
3. **运行等待**：双击 `6ghz-fresh.bat`（约 1～5 分钟）。中途可能自动黑屏重启，请勿拔线，等待末尾出现 **`整体结论：...（退出码 0）`** 即完成写入。

> [!TIP]
> 连上 Wi-Fi 后请到**路由器管理后台「已连接设备」**中核实头显是否真连在 6GHz 频段。内存国家码在重启后失效，重启后重跑 `6ghz-on.bat` 即可。

---

## 📦 文件用途一览

| 文件 / 目录 | 适用平台 | 用途说明 |
| --- | --- | --- |
| `6ghz-fresh.bat` | Windows | **全量首跑版**启动器（自动定位 Git Bash / WSL 并调用 `6ghz-fresh.sh`） |
| `6ghz-fresh.sh` | macOS / Linux | **全量首跑版**核心脚本（自包含内嵌设备端文件；不可用管道运行） |
| `6ghz-on.bat` | Windows | **轻量重跑版**启动器（调用 `6ghz-on.sh`，用于重启后重放、`--status`、`--reset`） |
| `6ghz-on.sh` | macOS / Linux | **轻量重跑版**核心脚本（不含内嵌文件，若文件缺失或损坏会安全中止） |
| `platform-tools/` | Windows | 精简版官方 ADB 组件（免安装，脚本自动调用） |
| `README.txt` | 全部 | 随压缩包附带的纯文本说明（精简版 + 详细版） |

---

## 🔧 前置准备与详细步骤

### 电脑端
- **Windows**：安装 [Git for Windows](https://git-scm.com/downloads)（默认选项一路下一步即可；也支持 WSL 兜底），准备一根支持数据传输的 USB 线。
- **macOS / Linux**：安装本机 `adb`（macOS: `brew install android-platform-tools`；Ubuntu/Debian: `sudo apt install adb`）。

### 头显端（只需设置一次）
1. 进入 **设置 → 关于本机**，连续点击「版本号」直至提示开启开发者选项。
2. 返回设置进入 **开发者选项**，打开 **USB 调试**。

### 运行说明
- 第 1 步：保存头显内正在进行的工作并关闭重要应用，用数据线连接电脑。
- 第 2 步：戴上头显并在「允许 USB 调试吗？」点 **允许**（若仅临时测试，建议不要勾选「始终允许」；脚本最长等待 3 分钟）。
- 第 3 步：首次运行 `6ghz-fresh.bat`，已部署过且重启后可运行 `6ghz-on.bat`。以屏幕最末尾的 **`整体结论：...（退出码 0）`** 为最终完成标志。
- 第 4 步：连网后请在路由器后台「已连接设备」确认实际链路频段（支持多链路 MLO 时，Android 单条频率读数可能仅代表主/最强链路）。

---

## 🛠 常用参数与退出码

三种操作模式**互斥**，同时传入冲突选项或非法格式将不触碰设备并返回退出码 `2`：

```bat
:: 1. 写入模式（默认）
6ghz-fresh.bat                         :: 写入 US，核实后默认停止 pbd 监听端点
6ghz-fresh.bat --country JP            :: 指定 2 位英文字母国家码
6ghz-fresh.bat --serial <序列号>       :: 连接多台设备时指定头显
6ghz-fresh.bat --max-tries 8           :: 调整最大尝试次数（默认 5）
6ghz-fresh.bat --keep-pbd              :: 保留临时服务 pbd 监听（默认用完即停）
6ghz-fresh.bat --force                 :: 即使国家码已一致也强制重跑

:: 2. 只读查询模式（不修改设备状态）
6ghz-on.bat --status                   :: 分项查询国家码、pbd 端点与活跃 Wi-Fi 频率

:: 3. 在线清除模式
6ghz-on.bat --reset                    :: 在线清除内存覆盖值（需 --keep-pbd 模式）
```

也支持环境变量（Windows `cmd` 请加双引号避免尾随空格；macOS/Linux 直接前置 `COUNTRY=JP ./6ghz-fresh.sh`）：
```bat
set "COUNTRY=JP" && 6ghz-fresh.bat
```

### 退出码约定（与屏幕末尾「整体结论」严格一致）

| 退出码 | 含义 |
| :---: | --- |
| `0` | 当前模式要求核实的检查项已通过（注：shell 侧仅能核实 `pbd` 端点无响应，无法独立证明后台进程退出；单条频率在多链路下仅反映主链路） |
| `1` | 设备执行失败，或重置 / 服务停止复检未通过 |
| `2` | 命令行参数或环境变量输入错误（含互斥冲突，未触碰设备） |
| `3` | 部分完成（`override` 已写入，但驱动国家码 `mDriverCountryCode` 尚未同步） |
| `4` | `--status` 查询存在未确认项（缺检测程序或异常、国家码异常/冲突、频段未确认） |

---

## 🧹 分项撤销与清理（不等同于恢复出厂设置）

1. **清除内存国家码与后台临时进程**：正常重启头显即可清除本次开机内存中的 `override` 并结束临时进程（仅重启不会删除设备端文件或改动调试授权）。
2. **删除设备端目录（`/data/local/tmp/cve99491`）**：清理前请先核实序列号与型号，切勿在多设备且目标不明时删除：
   ```bash
   adb devices
   adb -s <头显序列号> shell getprop ro.product.model
   adb -s <头显序列号> shell ls -la /data/local/tmp/cve99491
   # 确认型号为 B3110 且目录无误后执行删除
   adb -s <头显序列号> shell rm -rf /data/local/tmp/cve99491
   ```
3. **撤销 USB 调试授权与关闭开关（按需）**：
   - 在「开发者选项」点击 **撤销 USB 调试授权** 会清除该头显上曾经授权过的**全部电脑**（不仅限当前电脑），其他电脑下次连接需重新授权。
   - 关闭 **USB 调试** 后，其他依赖 ADB 的工具（如有线串流/侧载工具）也将无法连接，直至重新开启。

---

## 🙏 致谢与来源说明

- **特别感谢 [`pico-box`](https://github.com/Dounx/pico-box) 作者（[@Dounx](https://github.com/Dounx)）**：本工具包基于原仓库 [https://github.com/Dounx/pico-box](https://github.com/Dounx/pico-box) 公开的工具与临时提权方案整理、适配并优化而来，保留了其核心设备端二进制与内核适配成果。在此向原作者致以诚挚感谢！

---

## 📄 开源协议与实测环境

- 本仓库脚本部分采用 **GPL-2.0-only** 协议（详见 [LICENSE](LICENSE)）；`platform-tools/` 目录文件归属于 Google Android SDK Platform-Tools，遵循 [platform-tools/NOTICE.txt](platform-tools/NOTICE.txt)。
- 已在 **PICO Space Pro B3110**（固件内核 `6.12.58-android16-6-maybe-dirty-4k`）与 **Windows 11 + Git Bash** 环境下完成真机端到端实测验证。
