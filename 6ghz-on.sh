#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# 6ghz-on.sh — 【轻量重跑版】重启后快速重放 / --status 查询 / --reset 清除
#
# 脚本分工：
#   · 6ghz-fresh.bat / 6ghz-fresh.sh ：全量首跑版（自包含内嵌文件，全新设备或需修复文件时用）
#   · 6ghz-on.bat    / 6ghz-on.sh    ：本脚本（轻量版，不带内嵌文件；已部署设备重启后重放/查询/重置）
#
# 安全与责任声明：
#   本工具仅修改本次开机内存中的 Wi-Fi 国家码覆盖值（不刷分区、不解锁 Bootloader），
#   过程具有概率性并可能引发设备重启，使用前请保存数据并遵守当地无线电法规，风险自担。
#   实际能否使用 6GHz 取决于硬件、固件、路由器信道与法规，详见 README.txt。
#
# 用法：
#   ./6ghz-on.sh                         # 自动连唯一设备，写入国家码 US 并停止 pbd 端点
#   ./6ghz-on.sh --country JP            # 指定 2 位字母国家码
#   ./6ghz-on.sh --serial <序列号>        # 多设备时指定目标序列号
#   ./6ghz-on.sh --max-tries 8           # 加大重试次数（默认 5）
#   ./6ghz-on.sh --keep-pbd              # 保留临时服务 pbd 端点（默认用完即停端点）
#   ./6ghz-on.sh --status                # 只读查询：国家码、pbd 状态与活跃 Wi-Fi 频率
#   ./6ghz-on.sh --reset                 # 在线清除内存国家码覆盖值（需 pbd 正在监听）
set -uo pipefail

# ---- 0. 平台检测与参数解析 ----------------------------------------------------
IS_MSYS=0
IS_WSL=0
case "$(uname -s 2>/dev/null || true)" in
    MINGW*|MSYS*|CYGWIN*)
        IS_MSYS=1
        [ -d /usr/bin ] && PATH="/usr/bin:$PATH"
        ;;
esac
if [ "$IS_MSYS" = "0" ] && [ -r /proc/version ] && grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
    IS_WSL=1
fi

strip_ws() {
    printf '%s' "$1" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}

step()    { printf '\n\033[36m== %s ==\033[0m\n' "$*"; }
ok()      { printf '\033[32m%s\033[0m\n' "$*"; }
warn()    { printf '\033[33m%s\033[0m\n' "$*"; }
die()     { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }
arg_die() { printf '\033[31m参数错误（退出码 2）：%s\033[0m\n' "$*" >&2; exit 2; }

REMOTE_DIR=$(strip_ws "${REMOTE_DIR:-/data/local/tmp/cve99491}")
SOCK=$(strip_ws "${SOCK:-@picobox-pbd}")
COUNTRY=$(strip_ws "${COUNTRY:-US}")
ADB_EXPLICIT=$(strip_ws "${ADB:-}")
SERIAL=$(strip_ws "${SERIAL:-}")
MAX_TRIES=$(strip_ws "${MAX_TRIES:-5}")
FORCE=$(strip_ws "${FORCE:-0}")

ENV_HAS_KEEP=0; ENV_KEEP_VAL="0"
ENV_HAS_STOP=0; ENV_STOP_VAL="1"
if [ -n "${KEEP_PBD+x}" ]; then ENV_HAS_KEEP=1; ENV_KEEP_VAL=$(strip_ws "$KEEP_PBD"); fi
if [ -n "${STOP_PBD+x}" ]; then ENV_HAS_STOP=1; ENV_STOP_VAL=$(strip_ws "$STOP_PBD"); fi

usage() {
    cat <<'EOF'
用法: 6ghz-on.sh [选项]

模式选项（互斥，不可同时指定）:
  （无模式参数）         执行国家码覆盖写入与核实（默认模式）
      --status           只读查询国家码、pbd 服务状态与当前活跃 Wi-Fi 频率（不修改设备）
      --reset            在线清除内存中的国家码 override（需 pbd 正在监听）

写入与控制选项:
  -c, --country <CC>     目标 Wi-Fi 国家码（2 位英文字母，默认 US，仅写入模式可用）
  -s, --serial <ID>      指定 ADB 设备序列号（连多台设备时使用）
  -n, --max-tries <N>    临时提权最大尝试次数（正整数，默认 5，仅写入模式可用）
      --keep-pbd         完成后保留临时服务 pbd 监听（不可与 --stop-pbd 或 --status 同用）
      --stop-pbd         完成后停止 pbd 监听端点（默认行为，不可与 --keep-pbd 或 --status 同用）
      --force            即使当前国家码已一致也强制重新执行（仅写入模式可用）
  -h, --help             显示本帮助

退出码约定:
  0  目标检查项已确认（注：单频率在多链路下仅代表主链路；shell 仅能核实 pbd 端点无响应）
  1  执行失败或复检未通过（设备异常、内核不匹配、提权失败、国家码未确认或 pbd 停止未确认）
  2  命令行参数或环境变量输入错误（含互斥选项冲突、格式非法；不触碰设备）
  3  部分完成（override 已确认为目标国家码，但驱动国家码 mDriverCountryCode 尚未同步）
  4  --status 查询存在未确认项（pbd 缺检测程序或异常、国家码缺失/空白/冲突、或频率未确认）

环境变量（与命令行校验规则一致）:
  COUNTRY / SERIAL / MAX_TRIES / ADB / KEEP_PBD / STOP_PBD / FORCE / REMOTE_DIR / SOCK
EOF
}

ACTION="apply"
SAW_STATUS=0
SAW_RESET=0
SAW_APPLY_OPT=0
SAW_KEEP_PBD=0
SAW_STOP_PBD=0

while [ $# -gt 0 ]; do
    case "$1" in
        -c|--country)   [ $# -ge 2 ] || arg_die "缺少 --country 参数值"; COUNTRY=$(strip_ws "$2"); SAW_APPLY_OPT=1; shift 2 ;;
        --country=*)    COUNTRY=$(strip_ws "${1#*=}"); SAW_APPLY_OPT=1; shift ;;
        -s|--serial)    [ $# -ge 2 ] || arg_die "缺少 --serial 参数值"; SERIAL=$(strip_ws "$2"); shift 2 ;;
        --serial=*)     SERIAL=$(strip_ws "${1#*=}"); shift ;;
        -n|--max-tries) [ $# -ge 2 ] || arg_die "缺少 --max-tries 参数值"; MAX_TRIES=$(strip_ws "$2"); SAW_APPLY_OPT=1; shift 2 ;;
        --max-tries=*)  MAX_TRIES=$(strip_ws "${1#*=}"); SAW_APPLY_OPT=1; shift ;;
        --keep-pbd)     SAW_KEEP_PBD=1; shift ;;
        --stop-pbd)     SAW_STOP_PBD=1; shift ;;
        --force)        FORCE="1"; SAW_APPLY_OPT=1; shift ;;
        --status)       SAW_STATUS=1; ACTION="status"; shift ;;
        --reset)        SAW_RESET=1; ACTION="reset"; shift ;;
        -h|--help)      usage; exit 0 ;;
        *)              arg_die "未知选项: $1（使用 --help 查看用法）" ;;
    esac
done

# ---- R01 + R07：互斥意图与输入格式统一校验（错误一律退出码 2，绝不触碰设备）----
if [ "$SAW_STATUS" = "1" ] && [ "$SAW_RESET" = "1" ]; then
    arg_die "--status（只读查询）与 --reset（清除状态）互斥，不能同时指定"
fi
if [ "$SAW_KEEP_PBD" = "1" ] && [ "$SAW_STOP_PBD" = "1" ]; then
    arg_die "--keep-pbd 与 --stop-pbd 互斥，不能同时指定"
fi
if [ "$SAW_STATUS" = "1" ] && { [ "$SAW_APPLY_OPT" = "1" ] || [ "$SAW_KEEP_PBD" = "1" ] || [ "$SAW_STOP_PBD" = "1" ]; }; then
    arg_die "--status 为只读查询，不能与写入或服务控制选项（--country / --max-tries / --force / --keep-pbd / --stop-pbd）同时使用"
fi
if [ "$SAW_RESET" = "1" ] && [ "$SAW_APPLY_OPT" = "1" ]; then
    arg_die "--reset 不能与写入选项（--country / --max-tries / --force）同时使用"
fi

case "$FORCE" in 0|1) : ;; *) arg_die "FORCE 取值无效: '$FORCE'（仅允许 0 或 1）" ;; esac
if [ "$ENV_HAS_KEEP" = "1" ]; then
    case "$ENV_KEEP_VAL" in 0|1) : ;; *) arg_die "KEEP_PBD 取值无效: '$ENV_KEEP_VAL'（仅允许 0 或 1）" ;; esac
fi
if [ "$ENV_HAS_STOP" = "1" ]; then
    case "$ENV_STOP_VAL" in 0|1) : ;; *) arg_die "STOP_PBD 取值无效: '$ENV_STOP_VAL'（仅允许 0 或 1）" ;; esac
fi
if [ "$ENV_HAS_KEEP" = "1" ] && [ "$ENV_HAS_STOP" = "1" ] && [ "$ENV_KEEP_VAL" = "$ENV_STOP_VAL" ]; then
    arg_die "环境变量 KEEP_PBD=$ENV_KEEP_VAL 与 STOP_PBD=$ENV_STOP_VAL 语义冲突"
fi

STOP_PBD="1"
if [ "$SAW_KEEP_PBD" = "1" ]; then
    STOP_PBD="0"
elif [ "$SAW_STOP_PBD" = "1" ]; then
    STOP_PBD="1"
elif [ "$ENV_HAS_STOP" = "1" ]; then
    STOP_PBD="$ENV_STOP_VAL"
elif [ "$ENV_HAS_KEEP" = "1" ] && [ "$ENV_KEEP_VAL" = "1" ]; then
    STOP_PBD="0"
fi

COUNTRY=$(printf '%s' "$COUNTRY" | tr '[:lower:]' '[:upper:]')
case "$COUNTRY" in
    [A-Z][A-Z]) : ;;
    *) arg_die "国家码无效: '$COUNTRY'（必须是 2 位英文字母，如 US / JP / DE）" ;;
esac
case "$MAX_TRIES" in
    ''|*[!0-9]*|0) arg_die "MAX_TRIES 无效: '$MAX_TRIES'（必须是正整数）" ;;
esac
if [ -n "$SERIAL" ]; then
    printf '%s' "$SERIAL" | grep -Eq '^[A-Za-z0-9._:@-]+$' || arg_die "SERIAL 格式无效: '$SERIAL'"
fi
printf '%s' "$REMOTE_DIR" | grep -Eq '^/[A-Za-z0-9_./-]+$' || arg_die "REMOTE_DIR 格式无效: '$REMOTE_DIR'"
case "$REMOTE_DIR" in *..*) arg_die "REMOTE_DIR 不允许包含 ..: '$REMOTE_DIR'" ;; esac
printf '%s' "$SOCK" | grep -Eq '^[@/A-Za-z0-9_.-]+$' || arg_die "SOCK 格式无效: '$SOCK'"

# ---- 定位 adb ---------------------------------------------------------------
SELF="${BASH_SOURCE[0]:-$0}"
SELF_DIR=$(cd "$(dirname "$SELF" 2>/dev/null || echo .)" 2>/dev/null && pwd || dirname "$SELF" 2>/dev/null || echo .)

ADB_BIN=""
if [ -n "$ADB_EXPLICIT" ]; then
    if command -v "$ADB_EXPLICIT" >/dev/null 2>&1 || [ -x "$ADB_EXPLICIT" ]; then
        ADB_BIN="$ADB_EXPLICIT"
    else
        arg_die "指定的 ADB 路径不可执行: $ADB_EXPLICIT"
    fi
elif [ "$IS_MSYS" = "1" ] || [ "$IS_WSL" = "1" ]; then
    for cand in \
        "$SELF_DIR/platform-tools/adb.exe" \
        "$SELF_DIR/adb.exe" \
        "$HOME/AppData/Local/Android/Sdk/platform-tools/adb.exe"; do
        if [ -f "$cand" ] && [ -x "$cand" ]; then ADB_BIN="$cand"; break; fi
    done
    if [ -z "$ADB_BIN" ] && command -v adb.exe >/dev/null 2>&1; then
        ADB_BIN=$(command -v adb.exe)
    fi
    if [ -z "$ADB_BIN" ] && [ "$IS_MSYS" = "1" ] && command -v adb >/dev/null 2>&1; then
        ADB_BIN=$(command -v adb)
    fi
else
    if command -v adb >/dev/null 2>&1; then
        ADB_BIN=$(command -v adb)
    else
        for cand in \
            "$SELF_DIR/platform-tools/adb" \
            "$SELF_DIR/adb" \
            "/opt/homebrew/bin/adb" \
            "/usr/local/bin/adb" \
            "$HOME/Library/Android/sdk/platform-tools/adb" \
            "$HOME/Android/Sdk/platform-tools/adb"; do
            if [ -f "$cand" ] && [ -x "$cand" ]; then ADB_BIN="$cand"; break; fi
        done
    fi
fi
[ -n "$ADB_BIN" ] || die "找不到 adb（macOS: brew install android-platform-tools；Linux: sudo apt install adb；或用 ADB=/path/to/adb 指定）"

ADB=("$ADB_BIN")
[ -n "$SERIAL" ] && ADB=("$ADB_BIN" -s "$SERIAL")

adb_run() {
    if [ "$IS_MSYS" = "1" ]; then
        MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*" "${ADB[@]}" "$@"
    else
        "${ADB[@]}" "$@"
    fi
}
adb_raw() {
    if [ "$IS_MSYS" = "1" ]; then
        MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*" "$ADB_BIN" "$@"
    else
        "$ADB_BIN" "$@"
    fi
}
adbs() { adb_run shell "$@"; }
trim() { tr -d '\r'; }

# ---- R03：服务探测与停止（严格区分缺少检测程序 no_tool 与端点无响应 stopped）----
PBD="$REMOTE_DIR/pbd"
PBD_STATE=""
PBD_PROBE_ERR=""
probe_pbd() {
    local out rc
    PBD_STATE="unknown"
    PBD_PROBE_ERR=""
    out=$(adbs "if [ ! -x '$PBD' ]; then echo __NO_PBD_TOOL__; else '$PBD' ping '$SOCK' 2>&1; fi" 2>&1 | trim)
    rc=$?
    case "$out" in
        *__NO_PBD_TOOL__*)
            PBD_STATE="no_tool"
            PBD_PROBE_ERR="缺少检测程序 $PBD"
            return 1 ;;
        *PONG*)
            PBD_STATE="running"
            return 0 ;;
        *"pbd: cannot connect"*)
            PBD_STATE="stopped"
            return 0 ;;
        *)
            PBD_STATE="unknown"
            PBD_PROBE_ERR="${out:-exit=$rc}"
            return 1 ;;
    esac
}
pbd_up() { probe_pbd >/dev/null 2>&1 || true; [ "$PBD_STATE" = "running" ]; }

PBD_ITEM_OK=0
handle_pbd_post_action() {
    local stop_out i
    PBD_ITEM_OK=0
    probe_pbd || true
    if [ "$STOP_PBD" != "1" ]; then
        case "$PBD_STATE" in
            running)
                warn "  [单项] 临时服务 (pbd)：按 --keep-pbd 保持监听中 (${SOCK}，仅允许 root / adb uid 2000 访问，重启后消失)"
                PBD_ITEM_OK=1
                return 0 ;;
            stopped)
                printf '  [单项] 临时服务 (pbd)：端点当前未响应（已指定 --keep-pbd，进程退出状态需重启才能彻底确保）\n'
                PBD_ITEM_OK=1
                return 0 ;;
            *)
                warn "  [单项] 临时服务 (pbd)：检测依据不足（${PBD_PROBE_ERR:-状态未知}），无法核实服务监听状态或进程是否退出"
                PBD_ITEM_OK=0
                return 1 ;;
        esac
    fi

    case "$PBD_STATE" in
        stopped)
            ok "  [单项] 临时服务 (pbd)：服务端点未响应（pbd: cannot connect）；进程退出未确认（受 Android /proc 权限限制，彻底确保退出请重启头显）"
            PBD_ITEM_OK=1
            return 0 ;;
        no_tool|unknown)
            warn "  [单项] 临时服务 (pbd)：检测依据不足（${PBD_PROBE_ERR:-探测失败}），无法确认监听状态或进程是否退出——请重启头显"
            PBD_ITEM_OK=0
            return 1 ;;
    esac

    stop_out=$(adbs "'$PBD' stop '$SOCK'" 2>&1 | trim || true)
    for i in 1 2 3; do
        sleep 1
        probe_pbd || true
        if [ "$PBD_STATE" = "stopped" ]; then
            ok "  [单项] 临时服务 (pbd)：服务端点已停止响应；进程退出未确认（受 Android /proc 权限限制，彻底确保退出请重启头显）"
            PBD_ITEM_OK=1
            return 0
        fi
    done
    warn "  [单项] 临时服务 (pbd)：未能确认服务端点停止响应（stop 输出: ${stop_out:-无}；复检: ${PBD_STATE}${PBD_PROBE_ERR:+ / $PBD_PROBE_ERR}）——请重启头显"
    PBD_ITEM_OK=0
    return 1
}

get_boot_id() { adbs "cat /proc/sys/kernel/random/boot_id 2>/dev/null" 2>/dev/null | trim; }
get_uptime_sec() { adbs "cut -d. -f1 /proc/uptime 2>/dev/null" 2>/dev/null | trim; }

# ---- R04 + R06：国家码严格判读（区分明确 null、空白 EMPTY、2位字母、异常 INVALID 与冲突 CONFLICT）----
get_wifi_cc_info() {
    adbs "dumpsys wifi 2>/dev/null | grep -v 'rec\[' | grep -E '^[[:space:]]*(mOverrideCountryCode|mDriverCountryCode|currentCountryCode):'" 2>&1 | trim || true
}

parse_cc_field() {
    printf '%s\n' "$1" | awk -v key="$2" '
        {
            line = $0
            sub(/^[[:space:]]+/, "", line)
            if (index(line, key ":") == 1) {
                val = substr(line, length(key) + 2)
                sub(/^[[:space:]]+/, "", val)
                sub(/[[:space:]]+$/, "", val)
                lv = tolower(val)
                if (val == "") {
                    tok = "EMPTY"
                } else if (lv == "null" || lv == "(null)") {
                    tok = "NULL"
                } else if (val ~ /^[A-Za-z][A-Za-z]$/) {
                    tok = toupper(val)
                } else {
                    gsub(/,/, ";", val)
                    tok = "INVALID:" val
                }
                if (!(tok in seen)) {
                    seen[tok] = 1
                    order[++n] = tok
                }
            }
        }
        END {
            if (n == 0) {
                print "MISSING"
            } else if (n == 1) {
                print order[1]
            } else {
                out = "CONFLICT:"
                for (i = 1; i <= n; i++) out = out (i > 1 ? "," : "") order[i]
                print out
            }
        }
    '
}

is_two_letter_cc() {
    case "$1" in [A-Z][A-Z]) return 0 ;; *) return 1 ;; esac
}

# ---- R05 + R06：频率与多链路严格判读（与离线核验页信道规则一致，绝不静默丢弃异常值）----
FREQ_STATE=""
FREQ_DISPLAY=""
inspect_wifi_freq() {
    local status_out src parsed tag rest
    FREQ_STATE="unreadable"
    FREQ_DISPLAY="当前频段未确认（无法读取活跃连接记录，请在路由器的已连接设备中核实头显的实际链路）"

    status_out=$(adbs "cmd wifi status 2>/dev/null" 2>/dev/null | trim || true)
    if [ -n "$status_out" ]; then
        if printf '%s\n' "$status_out" | grep -qiE 'Wifi is (disabled|not connected)'; then
            FREQ_STATE="disconnected"
            FREQ_DISPLAY="已断开（设备回报当前未连接 Wi-Fi）"
            return 0
        fi
        src=$(printf '%s\n' "$status_out" | grep -E 'mWifiInfo|Frequency:|LinkId:|LinkFreq:' || true)
    else
        src=$(adbs "dumpsys wifi 2>/dev/null | grep -E '^[[:space:]]*mWifiInfo[[:space:]].*Supplicant state:[[:space:]]*COMPLETED.*Frequency:'" 2>/dev/null | trim || true)
    fi

    if [ -z "$src" ]; then
        return 0
    fi

    parsed=$(printf '%s\n' "$src" | awk '
        function band_of(n) {
            if (n == 2484 || (n >= 2412 && n <= 2472 && (n - 2412) % 5 == 0)) return "2.4 GHz"
            if (n >= 5160 && n <= 5885 && (n % 5) == 0) return "5 GHz"
            if (n == 5935 || (n >= 5955 && n <= 7115 && (n % 5) == 0)) return "6 GHz"
            return ""
        }
        {
            s = $0
            # 检查显式 MLO 链路条目（同一行同时带 LinkId 与 LinkFreq/Frequency）
            if (match(s, /LinkId:[[:space:]]*[0-9]+/)) {
                lid = substr(s, RSTART, RLENGTH)
                sub(/^LinkId:[[:space:]]*/, "", lid)
                rest_line = s
                if (match(rest_line, /(LinkFreq|Frequency):[[:space:]]*[^ ,;)\]]+/)) {
                    ft = substr(rest_line, RSTART, RLENGTH)
                    sub(/^(LinkFreq|Frequency):[[:space:]]*/, "", ft)
                    raw_all[++nraw] = "Link#" lid "=" ft
                    if (ft ~ /^[0-9]+$/) {
                        b = band_of(ft + 0)
                    } else {
                        b = ""
                    }
                    if (b == "") {
                        has_bad = 1
                    } else if (!(lid in seen_lid)) {
                        seen_lid[lid] = ft
                        mlo_list[++nmlo] = "链路 #" lid ": " ft " MHz (" b ")"
                    } else if (seen_lid[lid] != ft) {
                        lid_conflict = 1
                    }
                    next
                }
            }
            while (match(s, /Frequency:[[:space:]]*[^ ,;)\]]+/)) {
                tok = substr(s, RSTART, RLENGTH)
                sub(/^Frequency:[[:space:]]*/, "", tok)
                sub(/MHz$/, "", tok)
                raw_all[++nraw] = tok
                if (tok ~ /^[0-9]+$/) {
                    b = band_of(tok + 0)
                } else {
                    b = ""
                }
                if (b == "") {
                    has_bad = 1
                } else if (!(tok in seen_f)) {
                    seen_f[tok] = b
                    uniq_f[++nuniq] = tok
                }
                s = substr(s, RSTART + RLENGTH)
            }
        }
        END {
            if (nraw == 0) {
                print "UNREADABLE|"
                exit
            }
            raw_joined = ""
            for (i = 1; i <= nraw; i++) raw_joined = raw_joined (i > 1 ? ", " : "") raw_all[i]
            if (has_bad || lid_conflict) {
                print "INVALID|" raw_joined
                exit
            }
            if (nmlo >= 2 && nuniq <= 1) {
                out = ""
                for (i = 1; i <= nmlo; i++) out = out (i > 1 ? "；" : "") mlo_list[i]
                print "MLO|" out
                exit
            }
            if (nmlo == 1 && nuniq == 0) {
                print "KNOWN|" mlo_list[1]
                exit
            }
            if (nuniq == 1 && nmlo == 0) {
                f = uniq_f[1]
                print "KNOWN|" f " MHz (" seen_f[f] ")"
                exit
            }
            # 多条不同频率但缺乏明确单连接多链路归属
            amb = ""
            for (i = 1; i <= nuniq; i++) {
                f = uniq_f[i]
                amb = amb (i > 1 ? ", " : "") f " MHz [" seen_f[f] "]"
            }
            for (i = 1; i <= nmlo; i++) {
                amb = amb (amb != "" ? ", " : "") mlo_list[i]
            }
            print "AMBIGUOUS|" amb
        }
    ')

    tag="${parsed%%|*}"
    rest="${parsed#*|}"
    case "$tag" in
        KNOWN)
            FREQ_STATE="known"
            FREQ_DISPLAY="${rest}（单条读数在多链路 MLO 下仅代表主/最强链路，完整链路请在路由器核实）"
            ;;
        MLO)
            FREQ_STATE="mlo"
            FREQ_DISPLAY="多链路（${rest}；仍建议与路由器已连接设备列表交叉核对）"
            ;;
        AMBIGUOUS)
            FREQ_STATE="ambiguous"
            FREQ_DISPLAY="当前频段未确认（读到多条未明确归属的频率记录: ${rest}；请在路由器的已连接设备中核实头显的实际链路）"
            ;;
        INVALID)
            FREQ_STATE="invalid"
            FREQ_DISPLAY="当前频段未确认（读到异常或混合频率记录: ${rest}；请在路由器的已连接设备中核实头显的实际链路）"
            ;;
        *)
            FREQ_STATE="unreadable"
            FREQ_DISPLAY="当前频段未确认（未提取到频率字段，请在路由器的已连接设备中核实头显的实际链路）"
            ;;
    esac
}

# wait_boot [min_uptime_seconds]
wait_boot() {
    local min_up="${1:-0}" b="" up_s="" remain=0
    for _ in $(seq 1 80); do
        b=$(adbs getprop sys.boot_completed 2>/dev/null | trim || true)
        [ "$b" = "1" ] && break
        sleep 3
    done
    [ "$b" = "1" ] || return 1
    if [ "$min_up" -gt 0 ]; then
        up_s=$(get_uptime_sec || true)
        case "$up_s" in
            ''|*[!0-9]*) sleep "$min_up" ;;
            *)
                if [ "$up_s" -lt "$min_up" ]; then
                    remain=$((min_up - up_s))
                    printf '  设备刚开机（uptime %ss），等待 %ss 让系统沉降...\n' "$up_s" "$remain"
                    sleep "$remain"
                fi
                ;;
        esac
    fi
    return 0
}

# ---- 1. 等设备 ---------------------------------------------------------------
printf '============================================================================\n'
printf ' [6ghz-on.sh] 轻量重跑版：复用已部署文件重放 / --status 查询 / --reset 清除\n'
printf ' 声明：仅改内存国家码，不保证可用 6GHz；过程可能触发重启，请保存数据并遵守当地法规。\n'
printf '============================================================================\n'
step "等待设备"
ready=0
last_st=""
tick=0
detected_serial=""
for _ in $(seq 1 60); do
    tick=$((tick + 1))
    listing=$(adb_raw devices 2>/dev/null | trim | awk '/^List of devices attached/{go=1;next} go && NF>=2 && $1 !~ /^\*/ { print $1 "\t" $2 }' || true)
    if [ -n "$SERIAL" ]; then
        sel=$(printf '%s\n' "$listing" | awk -F'\t' -v s="$SERIAL" '$1 == s { print; exit }' || true)
    else
        sel="$listing"
        n=$(printf '%s\n' "$listing" | awk 'NF { c++ } END { print c+0 }')
        if [ "${n:-0}" -gt 1 ]; then
            warn "检测到多台设备——请用 --serial <序列号>（或 SERIAL=<序列号>）指定："
            printf '%s\n' "$listing" | sed 's/^/  /'
            die "设备过多"
        fi
    fi
    detected_serial=$(printf '%s\n' "$sel" | cut -f1 | head -1 || true)
    st=$(printf '%s\n' "$sel" | cut -f2 | head -1 || true)
    case "$st" in
        device) ready=1; break ;;
        unauthorized)
            if [ "$st" != "$last_st" ] || [ $((tick % 5)) -eq 0 ]; then
                warn "头显上正在显示「允许 USB 调试吗？」——请戴上头显点「允许」（等待中...）"
            fi ;;
        offline)
            if [ "$st" != "$last_st" ] || [ $((tick % 5)) -eq 0 ]; then
                warn "设备 offline（等待中...）"
            fi ;;
        *)
            if [ "$st" != "$last_st" ] || [ $((tick % 5)) -eq 0 ]; then
                warn "未发现设备——检查数据线；头显里开启开发者选项与 USB 调试，插上后会自动发现（等待中...）"
            fi ;;
    esac
    last_st="$st"
    sleep 3
done
[ "$ready" = "1" ] || die "设备未就绪（超时）—检查数据线 / USB 调试 / 授权弹窗"

if [ -z "$SERIAL" ] && [ -n "$detected_serial" ]; then
    SERIAL="$detected_serial"
    ADB=("$ADB_BIN" -s "$SERIAL")
fi

dev_model=$(adbs getprop ro.product.model 2>/dev/null | trim || true)
dev_device=$(adbs getprop ro.product.device 2>/dev/null | trim || true)
dev_arch=$(adbs uname -m 2>/dev/null | trim || true)
ok "设备: ${dev_model:-unknown} / ${dev_device:-unknown} (${SERIAL}, ${dev_arch:-unknown})"
wait_boot 0 || die "设备已连接但尚未完成开机——稍候重跑"

# ---- 快捷只读模式：--status（R03/R04/R05/R06：逐项展示，任何未确认项均保留进结论并退出 4）----
if [ "$ACTION" = "status" ]; then
    step "当前状态查询（只读）"
    unconfirmed=""
    add_unconfirmed() {
        if [ -z "$unconfirmed" ]; then unconfirmed="$1"; else unconfirmed="${unconfirmed}、$1"; fi
    }

    printf '  [单项] 内核版本: %s\n' "$(adbs uname -r 2>/dev/null | trim || true)"

    probe_pbd || true
    case "$PBD_STATE" in
        running)
            ok   "  [单项] 临时服务 (pbd)：端点响应中 ($SOCK)" ;;
        stopped)
            printf '  [单项] 临时服务 (pbd)：端点无响应（pbd: cannot connect %s；进程是否退出需重启才能彻底确保）\n' "$SOCK" ;;
        no_tool|unknown)
            warn "  [单项] 临时服务 (pbd)：检测依据不足，无法确认监听状态或进程是否退出（${PBD_PROBE_ERR:-探测失败}）"
            add_unconfirmed "pbd 服务状态未核实" ;;
    esac

    st_info=$(get_wifi_cc_info)
    [ -n "$st_info" ] && printf '%s\n' "$st_info" | sed 's/^/    /'
    st_ov=$(parse_cc_field "$st_info" "mOverrideCountryCode")
    st_dr=$(parse_cc_field "$st_info" "mDriverCountryCode")
    if [ "$st_ov" = "NULL" ] || is_two_letter_cc "$st_ov"; then
        printf '  [单项] 国家码覆盖值 (override): %s\n' "$st_ov"
    else
        warn "  [单项] 国家码覆盖值 (override): 未确认（${st_ov}）"
        add_unconfirmed "override 国家码异常或缺失(${st_ov})"
    fi
    if [ "$st_dr" = "NULL" ] || is_two_letter_cc "$st_dr"; then
        printf '  [单项] 驱动国家码 (driver): %s\n' "$st_dr"
    else
        warn "  [单项] 驱动国家码 (driver): 未确认（${st_dr}）"
        add_unconfirmed "驱动国家码异常或缺失(${st_dr})"
    fi

    inspect_wifi_freq
    case "$FREQ_STATE" in
        known|mlo)
            ok   "  [单项] 当前连接频段：${FREQ_DISPLAY}" ;;
        disconnected)
            printf '  [单项] 当前连接频段：%s\n' "$FREQ_DISPLAY" ;;
        *)
            warn "  [单项] 当前连接频段：${FREQ_DISPLAY}"
            add_unconfirmed "当前连接频段未确认" ;;
    esac

    if [ -n "$unconfirmed" ]; then
        warn "整体结论：状态查询存在未确认项——${unconfirmed}（退出码 4）。"
        exit 4
    fi
    if [ "$FREQ_STATE" = "disconnected" ]; then
        ok "整体结论：设备状态已读取（pbd 端点与国家码读数明确；当前 Wi-Fi 已断开，尚未核验无线连接频段；pbd 进程退出需重启才能彻底确保；退出码 0）。"
    else
        ok "整体结论：状态查询已读取（国家码、pbd 端点与活跃连接频率均已返回；多链路完整情况请以路由器为准，pbd 进程退出需重启才能彻底确保；退出码 0）。"
    fi
    exit 0
fi

# ---- 在线重置模式：--reset（R02/R03/R04：仅明确 NULL 判清空，先核实 pbd 再给整体结论）----
if [ "$ACTION" = "reset" ]; then
    step "清除内存 Wi-Fi 国家码 override"
    cur_info=$(get_wifi_cc_info)
    cur_ov=$(parse_cc_field "$cur_info" "mOverrideCountryCode")
    if [ "$cur_ov" = "NULL" ]; then
        [ -n "$cur_info" ] && printf '%s\n' "$cur_info" | sed 's/^/    /'
        ok "  [单项] 国家码覆盖值：当前明确为 null（无覆盖值）。"
        handle_pbd_post_action
        if [ "$PBD_ITEM_OK" != "1" ]; then
            die "整体结论：未完全确认（退出码 1）——国家码无覆盖值，但临时服务 (pbd) 状态未能核实，请重启头显。"
        fi
        ok "整体结论：内存国家码无覆盖值（退出码 0）——注意：设备端文件、USB 调试授权与 pbd 进程完全退出需按 README 分别核实或重启头显。"
        exit 0
    fi

    probe_pbd || true
    if [ "$PBD_STATE" != "running" ]; then
        die "整体结论：无法在线清除 override（当前 override=${cur_ov}，pbd 状态=${PBD_STATE}${PBD_PROBE_ERR:+ / $PBD_PROBE_ERR}；退出码 1）——请直接重启头显以清除内存中的国家码覆盖值。"
    fi

    res=$(adbs "'$PBD' exec '$SOCK' 'service call wifi 52'" 2>&1 | trim || true)
    printf '%s\n' "$res" | sed 's/^/  /'
    case "$res" in
        *"Result: Parcel(00000000"*) : ;;
        *)
            warn "service call wifi 52 未返回 Parcel(00000000)，尝试备用指令 cmd wifi force-country-code disabled..."
            fb=$(adbs "'$PBD' exec '$SOCK' 'cmd wifi force-country-code disabled'" 2>&1 | trim || true)
            [ -n "$fb" ] && printf '%s\n' "$fb" | sed 's/^/  /'
            ;;
    esac
    adbs "'$PBD' exec '$SOCK' 'cmd wifi start-scan'" >/dev/null 2>&1 || true
    sleep 2

    after_info=$(get_wifi_cc_info)
    [ -n "$after_info" ] && printf '%s\n' "$after_info" | sed 's/^/    /'
    after_ov=$(parse_cc_field "$after_info" "mOverrideCountryCode")
    if [ "$after_ov" = "NULL" ]; then
        ok "  [单项] 国家码覆盖值：已读到明确空值标记 (null)。"
    else
        warn "  [单项] 国家码覆盖值：覆盖值为空白、异常、未清空或记录互相矛盾（解析值: ${after_ov}）。"
    fi
    handle_pbd_post_action

    if [ "$after_ov" != "NULL" ]; then
        die "整体结论：恢复结果未确认（override=${after_ov}；退出码 1）——请核对上方输出或直接重启头显。"
    fi
    if [ "$PBD_ITEM_OK" != "1" ]; then
        die "整体结论：未完全确认（退出码 1）——国家码覆盖值已置为 null，但临时服务 (pbd) 停止检查未通过，请重启头显。"
    fi
    ok "整体结论：内存国家码覆盖值已置为 null（退出码 0）——注意：设备端文件、USB 调试授权与 pbd 进程完全退出不在本次在线重置确认范围内，请按 README 分别处理。"
    exit 0
fi

# ---- 输出统一收尾函数（R02/R08：全部单项检查跑完后，最后输出唯一整体结论并与退出码严格一致）----
finish_apply_report() {
    local ov="$1" dr="$2" note_prefix="${3:-}"
    if [ "$ov" != "$COUNTRY" ]; then
        warn "  [单项] 国家码配置：override 解析结果为 ${ov}（期望唯一值 ${COUNTRY}），driver 为 ${dr}。"
        handle_pbd_post_action || true
        die "整体结论：失败（退出码 1）——国家码覆盖值未确认为 ${COUNTRY}（实际: ${ov}），请核对 dumpsys 输出后重试。"
    fi

    if [ "$dr" = "$COUNTRY" ]; then
        ok "  [单项] 国家码配置：${note_prefix}override 与驱动国家码读数一致（均为 ${COUNTRY}）。"
    else
        warn "  [单项] 国家码配置：${note_prefix}override 已为 ${COUNTRY}，但驱动国家码 (mDriverCountryCode=${dr}) 尚未同步（可能 Wi-Fi 处于关闭状态）。"
    fi

    inspect_wifi_freq
    case "$FREQ_STATE" in
        known|mlo)    ok   "  [单项] 当前连接频段：${FREQ_DISPLAY}" ;;
        disconnected) printf '  [单项] 当前连接频段：%s\n' "$FREQ_DISPLAY" ;;
        *)            warn "  [单项] 当前连接频段：${FREQ_DISPLAY}" ;;
    esac

    handle_pbd_post_action

    cat <<EOF

  · 提示：国家码配置并不保证能扫描或连上 6GHz（还取决于硬件/固件支持、路由器 6GHz
    信道配置与所在地法规）；实际连接频段请以路由器已连接设备列表为准。
  · 清理范围：重启头显仅清除内存国家码并结束临时进程，不会自动删除 $REMOTE_DIR
    或撤销 USB 调试授权（撤销授权会影响该头显上所有已授权电脑，详见 README.txt）。
EOF

    if [ "$PBD_ITEM_OK" != "1" ]; then
        die "整体结论：未完全确认（退出码 1）——国家码已为 ${COUNTRY}，但临时服务 (pbd) 状态未能确认停止，请重启头显。"
    fi
    if [ "$dr" != "$COUNTRY" ]; then
        warn "整体结论：部分完成（退出码 3）——override 已写入 ${COUNTRY}，但驱动国家码（${dr}）尚未同步；请打开或开关一次 Wi-Fi 后用 --status 复核。"
        exit 3
    fi
    ok "整体结论：国家码配置读数一致为 ${COUNTRY}（退出码 0）——当前连接频段（${FREQ_STATE}）与 pbd 进程完全退出仍需按上方单项说明分别确认。"
    exit 0
}

# ---- 若目标国家码已生效，直接跳过漏洞触发（避免无谓 panic）---------------------
if [ "$FORCE" != "1" ]; then
    cur_info=$(get_wifi_cc_info)
    cur_ov=$(parse_cc_field "$cur_info" "mOverrideCountryCode")
    cur_dr=$(parse_cc_field "$cur_info" "mDriverCountryCode")
    if [ "$cur_ov" = "$COUNTRY" ]; then
        step "检查当前国家码（已命中目标值，跳过漏洞触发）"
        [ -n "$cur_info" ] && printf '%s\n' "$cur_info" | sed 's/^/    /'
        finish_apply_report "$cur_ov" "$cur_dr" "（未重复触发提权）"
    fi
fi

# ---- 2. 检查已部署 payload（含空文件 / panic 清零 / ELF 魔数校验）--------------
step "检查 exploit payload"
miss=""
corrupt=""
for f in exp pbd profile.json; do
    if ! adbs "[ -s '$REMOTE_DIR/$f' ]" 2>/dev/null; then
        miss="$miss $f"
    fi
done
[ -z "$miss" ] || die "payload 缺失或为空:$miss
  请先运行 6ghz-fresh.bat（或 ./6ghz-fresh.sh）完成部署。"

for bin in exp pbd; do
    magic=$(adbs "dd if='$REMOTE_DIR/$bin' bs=4 count=1 2>/dev/null | tr -d '\000'" 2>/dev/null | trim || true)
    case "$magic" in
        *ELF*) : ;;
        *) corrupt="$corrupt $bin" ;;
    esac
done
[ -z "$corrupt" ] || die "检测到损坏/被清零的文件:$corrupt
  请运行 6ghz-fresh.bat（或 ./6ghz-fresh.sh）自动修复并重新部署。"

adbs "chmod 755 '$REMOTE_DIR/exp' '$REMOTE_DIR/pbd' 2>/dev/null; true" >/dev/null 2>&1 || true
ok "payload 就绪: $REMOTE_DIR"

# ---- 3. 内核 vs profile（严格 fail-closed）------------------------------------
step "校验内核与 profile"
[ "$dev_arch" = "aarch64" ] || die "架构不匹配：设备为 '${dev_arch:-unknown}'，本工具仅支持 arm64 (aarch64)"
dev_k=$(adbs uname -r 2>/dev/null | trim || true)
prof_k=$(adbs "sed -n 's/.*\"release\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p' '$REMOTE_DIR/profile.json' 2>/dev/null | head -1" | trim || true)
[ -n "$dev_k" ] || die "无法读取设备内核版本（ADB 连接异常），已中止以防误触发 panic"
[ -n "$prof_k" ] || die "无法读取 profile.json 中的 release（文件可能已损坏），请运行 6ghz-fresh 修复"
if [ "$dev_k" != "$prof_k" ]; then
    die "内核与 profile 不匹配（强行触发必然 panic）:
  设备:    $dev_k
  profile: $prof_k
  系统升级 (OTA) 后需要获取适配新内核的版本。"
fi
ok "内核匹配: $dev_k"

# ---- 4/5. 临时 Root（带跨重启重试、智能 PARKED 处理与快速失败检测）-------------
step "检查临时 Root daemon"
if pbd_up; then
    ok "pbd 已在运行，跳过 exploit"
else
    rooted=0
    try=0
    while [ "$try" -lt "$MAX_TRIES" ]; do
        try=$((try + 1))
        printf '\n\033[36m-- 第 %d/%d 次触发 exploit（CVE-2026-99491）--\033[0m\n' "$try" "$MAX_TRIES"

        wait_boot 35 || die "设备不可达 / 未完成开机"

        boot_before=""
        for _ in 1 2 3; do
            boot_before=$(get_boot_id || true)
            [ -n "$boot_before" ] && break
            sleep 1
        done
        [ -n "$boot_before" ] || die "无法读取设备 boot_id，中止"

        parked_id=$(adbs "tr -d '\000\r\n' < '$REMOTE_DIR/PARKED' 2>/dev/null" 2>/dev/null || true)
        if [ -n "$parked_id" ] && [ "$parked_id" = "$boot_before" ]; then
            warn "检测到当前 boot 已存在 PARKED 锚点——执行安全重启后再试..."
            adb_run reboot >/dev/null 2>&1 || true
            sleep 5
            wait_boot 35 || die "重启后设备未就绪"
            boot_before=$(get_boot_id || true)
            [ -n "$boot_before" ] || die "重启后无法读取 boot_id"
        fi

        adbs "rm -f '$REMOTE_DIR/PARKED' '$REMOTE_DIR/exp.bootid' '$REMOTE_DIR/exp_6ghz.log'" >/dev/null 2>&1 || true
        adbs "input keyevent 224" >/dev/null 2>&1 || true

        launch=$(adbs "cd '$REMOTE_DIR' && CVE99491_CMD='$PBD serve $SOCK' nohup ./exp --mode=real_cred --profile ./profile.json </dev/null >exp_6ghz.log 2>&1 & echo LAUNCHED:\$!" 2>&1 | trim || true)
        exp_pid=""
        case "$launch" in
            *LAUNCHED:*)
                exp_pid=$(printf '%s\n' "$launch" | sed -n 's/.*LAUNCHED:\([0-9][0-9]*\).*/\1/p' | head -1)
                ;;
            *) warn "启动命令可能没发出去: $launch" ;;
        esac

        # 轮询 PONG；同时监视 boot_id 变化（panic => 重启）、PARKED 标记（失败占位）与 exp 提前退出
        up=0; rebooted=0; saw_offline=0; parked_now=0; dead_streak=0
        for tick in $(seq 1 90); do
            sleep 2
            if pbd_up; then up=1; break; fi
            now=$(get_boot_id || true)
            if [ -z "$now" ]; then
                saw_offline=1
                continue
            fi
            if [ "$now" != "$boot_before" ]; then
                rebooted=1; break
            fi
            # 若 exp 失败后进入 PARKED 休眠占位，无需空等 180 秒，立即跳出进入重启重试
            parked_cur=$(adbs "tr -d '\000\r\n' < '$REMOTE_DIR/PARKED' 2>/dev/null" 2>/dev/null || true)
            if [ -n "$parked_cur" ] && [ "$parked_cur" = "$boot_before" ]; then
                if pbd_up; then up=1; break; fi
                parked_now=1
                break
            fi
            # 设备在线且未重启：检测 exp 是否已提前退出，避免白等 3 分钟
            if [ "$tick" -ge 3 ] && [ -n "$exp_pid" ]; then
                if adbs "kill -0 '$exp_pid' 2>/dev/null || pidof exp >/dev/null 2>&1" 2>/dev/null; then
                    dead_streak=0
                else
                    dead_streak=$((dead_streak + 1))
                    if [ "$dead_streak" -ge 2 ]; then
                        if pbd_up; then up=1; fi
                        break
                    fi
                fi
            fi
        done

        if [ "$up" = "1" ]; then
            rooted=1
            break
        fi
        if [ "$rebooted" = "1" ]; then
            warn "设备在 exploit 期间重启了（kernel panic）—等新的开机完成后自动重试"
            continue
        fi
        if [ "$parked_now" = "1" ]; then
            warn "本次触发未命中并已进入 PARKED 保护占位（日志尾部如下）—立即安全重启后重试:"
            adbs "tail -c 1000 '$REMOTE_DIR/exp_6ghz.log' 2>/dev/null | tr -d '\000'" 2>/dev/null | trim | sed 's/^/  /' || true
            continue
        fi
        if [ "$saw_offline" = "1" ]; then
            warn "设备中途掉线（可能正在重启或 USB 瞬断）—等待恢复后继续重试"
            continue
        fi
        warn "本次未能拉起 pbd — 日志尾部:"
        adbs "tail -c 2000 '$REMOTE_DIR/exp_6ghz.log' 2>/dev/null | tr -d '\000'" 2>/dev/null | trim | sed 's/^/  /' || true
    done

    [ "$rooted" = "1" ] || die "连续 $MAX_TRIES 次未能拉起 pbd — 重启设备后重跑，或查看 $REMOTE_DIR/exp_6ghz.log"
    ok "临时 Root 已就绪"
fi

# ---- 6. 写国家码 override ----------------------------------------------------
step "写入 Wi-Fi 国家码 override = $COUNTRY"
cc_ok=0
for _ in 1 2 3; do
    res=$(adbs "'$PBD' exec '$SOCK' 'service call wifi 51 s16 $COUNTRY'" 2>&1 | trim || true)
    printf '%s\n' "$res" | sed 's/^/  /'
    case "$res" in
        *"Result: Parcel(00000000"*) cc_ok=1; break ;;
    esac
    sleep 3
done
if [ "$cc_ok" != "1" ]; then
    warn "service call wifi 51 未返回 Parcel(00000000)，尝试备用指令 cmd wifi force-country-code..."
    fb=$(adbs "'$PBD' exec '$SOCK' 'cmd wifi force-country-code enabled $COUNTRY'" 2>&1 | trim || true)
    [ -n "$fb" ] && printf '%s\n' "$fb" | sed 's/^/  /'
fi
adbs "'$PBD' exec '$SOCK' 'cmd wifi start-scan'" >/dev/null 2>&1 || true

# ---- 7. 分项核实与整体结论 ---------------------------------------------------
step "分项核实与收尾"
sleep 2
info=$(get_wifi_cc_info)
ov_val=$(parse_cc_field "$info" "mOverrideCountryCode")
dr_val=$(parse_cc_field "$info" "mDriverCountryCode")
if [ "$dr_val" != "$COUNTRY" ]; then
    sleep 2
    info=$(get_wifi_cc_info)
    ov_val=$(parse_cc_field "$info" "mOverrideCountryCode")
    dr_val=$(parse_cc_field "$info" "mDriverCountryCode")
fi
[ -n "$info" ] && printf '%s\n' "$info" | sed 's/^/    /'
finish_apply_report "$ov_val" "$dr_val" ""
