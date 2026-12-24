════════════════════════════════════════════════════════════════
 PICO Space Pro（B3110）6GHz Wi-Fi 国家码辅助工具包 · DirtyWrap 版 · 使用说明
════════════════════════════════════════════════════════════════

【30 秒速览】
  6ghz-新固件1218后-开启apply.bat    重启头显后双击：写入国家码 override = US（十几秒到约 3 分钟）
  6ghz-新固件1218后-查询status.bat   只读查看：国家码 + 当前连接频段（不改动设备）
  6ghz-新固件1218后-还原restore.bat  还原被改写的系统程序（正常结束时用不到）

  适用设备：PICO Space Pro 国行 B3110
  适用固件：2026-12-22 之后的版本（构建号 20261218032653）。
            更早的固件请用仓库根目录的 6ghz-旧固件1218前-首跑fresh / 6ghz-旧固件1218前-重跑on。
  实测固件：构建号 20261218032653（PICO OS 6.4.0 / Android 16，内核 6.12.58-android16-6-maybe-dirty-4k）
  电脑环境：Windows + Git for Windows（https://git-scm.com/downloads）+ 能传数据的 USB 线
  实测结果：2026-12-23 写入成功并连上 6GHz（6115MHz，Wi-Fi 7，链路速率 3843Mbps）

【怎么用】
  1. 保存头显里未保存的内容（运行期间 /system/bin/cmd 会暂时失效，见下文）。
  2. 头显开启「开发者选项 → USB 调试」，用数据线连电脑；
     戴上头显，在「允许 USB 调试吗？」里点「允许」。
  3. 双击 6ghz-新固件1218后-开启apply.bat，等待末尾出现
       整体结论：已以 root 写入国家码 override = US（退出码 0）
     全程通常十几秒到约 3 分钟：bugreportz 有时要先等约 2 分钟才拉起 dumpstate，属正常。中途别拔线。
     头显上可能出现 bugreport 相关通知，不用处理，也不会弹确认框。
  4. 在头显的 Wi-Fi 设置里连接 6GHz 网络。想核对实际频段：双击 6ghz-新固件1218后-查询status.bat，
     Frequency ≥ 5925MHz 即表示连在 6GHz。
  ※ 国家码 override 只存在于本次开机，重启即失效；重启后再双击 6ghz-新固件1218后-开启apply.bat。
  ※ 若国家码已经是 US，6ghz-新固件1218后-开启apply.bat 会直接跳过，不重复触发。

【它做了什么】
  本工具按「现状」提供，仅供个人在自己的设备上做技术调试。
  它不刷分区、不解锁 Bootloader，全程只改内存：

    1. 利用 CVE-2026-145930（Dirty Wrap，Linux kTLS 的页缓存覆写漏洞）把
       /system/bin/cmd 入口处的页缓存换成一段约 700 字节的小代码。
       这段代码对非 root 进程什么都不做。
    2. 运行 bugreportz -s，系统会以 root 启动 dumpstate 服务；它启动约 1 秒后会执行 cmd。
    3. 小代码以 uid 0 执行 service call wifi 51 s16 US
       （即 WifiManager.setOverrideCountryCode），这是普通 shell 权限做不到的。
    4. 用同样的手法把 /system/bin/cmd 的原始字节写回，并用 md5 核对与磁盘原件一致。
       bugreport 的内容直接丢弃，不保存到头显。

  /system 分区是只读的 erofs 并受 dm-verity 保护，被改写的只是内存里的页缓存，
  不可能写入磁盘；即使步骤 4 失败，重启也会恢复原样。

【运行期间会发生什么】
  · 从开始覆写到还原完成（十几秒到约 3 分钟），/system/bin/cmd 对所有调用者都返回空结果。
    这是本工具最主要的副作用，所以请先保存工作。
  · 头显会多出几条 tag 为 DirtyWrap 的 logcat 记录，用来自证执行身份。
  · 中途拔线或关机：/system/bin/cmd 会保持失效直到重启，或运行 6ghz-新固件1218后-还原restore.bat。
  · 开发阶段的早期版本曾因还原片段过短，导致 cmd 和 dumpsys 崩溃约 1 分钟，
    并在头显上留下几条崩溃记录（/data/syslog/stabd/）。该问题已修正：
    还原片段改为 2048 字节，并在还原后核对 md5。

【安全与合规】
  · 修改国家码不保证一定能用 6GHz，还取决于硬件、固件、路由器信道与信号。
  · 各国家/地区对 6GHz 频段的开放范围、发射功率与室内外使用有不同规定。
    把国家码覆盖为 US 仅用于技术测试，请遵守所在地无线电法规，责任由使用者自担。
  · 本工具依赖一个已公开的内核漏洞。上游修复已进入 6.12.122 等稳定版；
    以后的系统更新若包含该修复，本工具会失效（表现为「未观察到 root 执行」）。

【系统升级之后】
  6ghz-新固件1218后-apply.sh 里记录了 /system/bin/cmd 的整文件 md5（ORIG=）与实测构建号（BUILD_OK=）。
  系统更新后该文件若有变化，工具会在写入前拒绝运行，不会写坏文件。届时：

    1. 在本目录打开命令行，拉取新的系统程序：
         ..\platform-tools\adb.exe pull /system/bin/cmd cmd.bin
    2. python src\prep_target.py cmd.bin
       它会重新生成 device\orig_cmd.bin，并打印新的 md5。
    3. 把打印的 md5 填入 6ghz-新固件1218后-apply.sh 的 ORIG=，构建号填入 BUILD_OK=。

  如果内核版本也升了（安全补丁日期晚于 2026-12），漏洞本身可能已被修补，
  上述步骤做了也没用——这说明该方案到此为止，不是配置问题。

【常见问题】
  问：一直「等待头显就绪」？
  答：换一根能传数据的线；确认 USB 调试已开；戴上头显点「允许」。

  问：提示「未观察到 root 执行」？
  答：重启头显后重试一次。仍失败则见上一节——多半是系统更新修补了漏洞。
      失败时工具同样会自动还原，/system/bin/cmd 不会保持被改写状态。

  问：国家码已是 US，但搜不到 6GHz？
  答：确认路由器的 6GHz 已开启且已通电；开关一次头显 Wi-Fi 再扫。
      注意：不要用 cmd wifi list-scan-results 判断，它对 shell 隐藏 6GHz 条目；
      以 6ghz-新固件1218后-查询status.bat 显示的 Frequency 为准。

  问：怎么彻底清除？
  答：重启头显即清除内存中的国家码 override。想删除设备端文件：
        adb shell rm -rf /data/local/tmp/dw
      想撤销 USB 调试授权：开发者选项 →「撤销 USB 调试授权」。

【目录说明】
  6ghz-新固件1218后-开启apply.bat / 6ghz-新固件1218后-查询status.bat / 6ghz-新固件1218后-还原restore.bat   双击入口（自动寻找 Git Bash）
  6ghz-新固件1218后-apply.sh                                        实际逻辑（三种模式：默认 / --status / --restore）
  adb：用仓库根目录的 platform-tools\（与本目录同级，不重复附带），没有时用 PATH 里的 adb
  device\                                              运行时推送到头显 /data/local/tmp/dw/ 的文件
      dw                                               页缓存覆写工具（C 移植，确定性路线）
      stub_cmd.bin                                     植入 /system/bin/cmd 的小代码
      orig_cmd.bin                                     还原用的原始字节
      dropfile / pcstat / directread                   调试辅助：页缓存驱逐 / 驻留查询 / 绕过缓存读盘
  src\                                                 全部源码与重新编译脚本
      dw.c stub_wifi.S dropfile.c pcstat.c directread.c hello.c stub_test.S
      build.sh                                         重新编译（需要 pip install ziglang pyelftools）
      prep_target.py                                   系统升级后重新生成还原字节
      reference-poc\                                   公开的 DirtyWrap PoC（MIT，见下）

【关于仓库根目录的旧工具】
  根目录的 6ghz-旧固件1218前-首跑fresh / 6ghz-旧固件1218前-重跑on 基于 CVE-2026-99491，在 2026-12-22 的系统更新
  （构建 20261218032653）之后失效（[-] KASLR leak failed）。
  本目录是它在新固件上的替代方案：漏洞和取得 root 的方式都换了，
  只有最后一步（写入国家码 override）相同。

【来源与致谢】
  · 原工具包（仓库根目录的 6ghz-旧固件1218前-首跑fresh / 6ghz-旧固件1218前-重跑on）：本目录是在它的基础上迭代的，沿用了同样的用法
    和最后一步写入国家码的命令；原路线来自 CVE-2026-99491 的作者（woshigenm、Aoki-Shinshi）
    和 Dounx/pico-box。在此致谢。
  · 漏洞 PoC：DirtyWrap by Juan Agustin Niccolini（MIT License）
      https://github.com/agusnicco/DirtyWrap   技术文章 https://agus.red/DirtyWrap
      src\reference-poc\ 为其原样副本；src\dw.c 是它向 Android/arm64 的 C 移植。
  · adb：Android SDK Platform-Tools（Apache License 2.0，见 platform-tools\NOTICE.txt）。
  · 本目录的脚本与源码按 GPL-2.0-only 授权（与仓库一致）；dw.c 移植自上面的 MIT PoC，
    原声明保留在 src\reference-poc\。不附带任何担保。
