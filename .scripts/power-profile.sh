#!/usr/bin/env bash
# Power-profile switch for this laptop (Redmi/TIMI A7S, bitland-mifs-wmi EC).
#
#   power-profile.sh              # cycle: 省电 <-> 性能
#   power-profile.sh saver        # 省电   (EC low-power)
#   power-profile.sh performance  # 性能   (EC performance，走 ppd 的 balanced 档)
#   power-profile.sh balanced     # 会提示「此 EC 不支持」
#   power-profile.sh status       # 只报告当前状态
#
# 实测结论（2026-11）：
#   * ppd 的 `performance` 档在这台机器上被 EC 拒绝：
#       Operation not supported (15)
#   * ppd 的 `balanced` 档写下去，EC 直接落到 `performance`（极速）：
#       ppd=balanced -> platform_profile=performance, epp=performance
#     所以「性能」的开关是 `powerprofilesctl set balanced`。
#   * EC 声称支持 low-power|balanced|balanced-performance|performance 四档
#     （/sys/firmware/acpi/platform_profile_choices），但实测**只有两个可写**：
#         low-power  (静谧/省电)   -> OK
#         balanced   (-> 读回 performance, 极速/性能) -> OK
#         performance             -> EOPNOTSUPP ✗
#         balanced-performance    -> EOPNOTSUPP ✗
#     所以没有「均衡」档，实际只有两档。root helper 保留备用：
#       /usr/local/bin/power-profile-ec  +  /etc/sudoers.d/power-profile-ec
#   * ppd 自己切换时不会碰「均衡」；反过来，直接用 helper 写 EC 之后 ppd 的
#     get 值会过期，本脚本一律以 EC 的实际值为准。

set -u

STAMP="$HOME/.cache/power-profile/last-switch"

notify() {
    command -v notify-send >/dev/null 2>&1 || return 0
    notify-send -a "电源模式" -u "${3:-low}" "$1" "$2" 2>/dev/null || true
}

# 打标记：告诉 quickshell 的 Power.qml「这次是我改的，别再弹一次」
stamp() {
    mkdir -p "$(dirname "$STAMP")" 2>/dev/null
    date +%s%3N > "$STAMP" 2>/dev/null || true
}

if ! command -v powerprofilesctl >/dev/null 2>&1; then
    notify "电源模式" "找不到 powerprofilesctl" critical
    exit 1
fi

trim() { printf '%s' "$1" | tr -d '[:space:]'; }

# EC 的真实档位（ppd 显示值不可靠，以这个为准）
ec_profile() { trim "$(cat /sys/firmware/acpi/platform_profile 2>/dev/null)"; }

friendly() {
    case "$1" in
        low-power)             echo "省电" ;;
        balanced-performance)  echo "均衡" ;;
        balanced|performance)  echo "性能" ;;
        "")                    echo "未知" ;;
        *)                     echo "$1" ;;
    esac
}

# 只有 low-power 和 performance 可写（见文件头），没有「均衡」
TARGETS=(low-power performance)
CURRENT="$(ec_profile)"

# ---- 参数解析 ----
mode=""
case "${1:-}" in
    "")           mode=cycle ;;
    status)       printf 'EC=%s ppd=%s epp=%s\n' \
                      "${CURRENT:-未知}" \
                      "$(powerprofilesctl get 2>/dev/null)" \
                      "$(trim "$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null)")"
                  exit 0 ;;
    performance|perf|fast|极速)                  want=performance ;;
    balanced|balanced-performance|mid|均衡)      want=unsupported ;;
    power-saver|powersaver|saver|quiet|静谧|省电) want=low-power ;;
    *) echo "usage: $0 [saver|balanced|performance|status]" >&2; exit 2 ;;
esac

if [ "$mode" = cycle ]; then
    # 找到当前档位，取下一个；认不出来就从省电开始
    idx=-1
    for i in "${!TARGETS[@]}"; do
        [ "${TARGETS[$i]}" = "$CURRENT" ] && idx=$i
    done
    if [ "$idx" -lt 0 ]; then
        # 认不出当前档位（比如 kernel 换了）：从省电开始
        want="${TARGETS[0]}"
    else
        want="${TARGETS[$(( (idx + 1) % ${#TARGETS[@]} ))]}"
    fi
fi

if [ "$want" = unsupported ]; then
    notify "电源模式" "此 EC 不支持均衡档（只有 省电/性能）" critical
    exit 1
fi

if [ "$want" = "$CURRENT" ]; then
    notify "电源模式" "已经是 $(friendly "$want")"
    exit 0
fi

# ---- 执行切换 ----
stamp

case "$want" in
    low-power)
        # ppd: power-saver -> EC low-power
        powerprofilesctl set power-saver 2>/dev/null || {
            notify "切换失败" "ppd 设置 power-saver 失败" critical; exit 1; }
        ;;
    performance)
        # ppd 的 balanced 档 = EC performance（见文件头）
        powerprofilesctl set balanced 2>/dev/null || {
            notify "切换失败" "ppd 设置 balanced 失败" critical; exit 1; }
        ;;
esac

# ---- 校验：等 EC 生效，最多 ~1s ----
new=""
for _ in $(seq 1 10); do
    new="$(ec_profile)"
    [ "$new" = "$want" ] && break
    sleep 0.1
done

if [ "$new" = "$want" ]; then
    notify "电源模式" "已切换到 $(friendly "$want")"
else
    notify "切换失败" "期望 $(friendly "$want")，实际 $(friendly "$new")" critical
    exit 1
fi
