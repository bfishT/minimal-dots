#!/usr/bin/env bash
# 找出 "切换 workspace 卡顿" 的真正原因。
# 每步只改一个变量 -> 切几次 workspace -> 回答 y/n -> 自动回滚。
# 回滚用的是 hyprctl reload（重新读取 ~/.config/hypr/hyprland.lua），
# 所以你随时 Ctrl-C 也不会把桌面留在半改状态。
#
#   ./hypr-stutter-bisect.sh          # 逐项测试
#   ./hypr-stutter-bisect.sh --list   # 只看测试项

set -u
command -v hyprctl >/dev/null || { echo "hyprctl 不在 PATH"; exit 1; }

apply() { hyprctl eval "$1" >/dev/null 2>&1 || { echo "  !! eval 失败: $1"; return 1; }; }
rollback() { hyprctl reload >/dev/null 2>&1; sleep 1; }

ask() {
  local label="$1"
  echo
  echo "────────────────────────────────────────────────────────"
  echo " 现在：【$label】"
  echo " 请来回切几次 workspace（ALT+1/2/3/4，ALT+backspace 到 11）"
  echo -n " 还卡吗？ [y=还卡 / n=不卡了 / s=跳过 / q=退出] "
  read -r ans < /dev/tty
  case "${ans:-y}" in
    n|N) return 0 ;;
    q|Q) rollback; echo "已回滚，退出。"; exit 0 ;;
    *)   return 1 ;;
  esac
}

STEPS=(
  "动画全关|hl.config({animations={enabled=false}})"
  "workspace 动画去掉淡入混合 (slidefade 20% -> slide)|hl.animation({leaf=\"workspaces\", enabled=true, speed=4, bezier=\"default\", style=\"slide\"})"
  "关窗口阴影 + 圆角归零|hl.config({decoration={shadow={enabled=false}, rounding=0}})"
  "关 Color Management 管线 (CTM/ICC)|hl.config({render={cm_enabled=false, non_shader_cm=0}})"
  "关内部 FP16 缓冲区|hl.config({render={use_fp16=0}})"
  "改用硬件光标|hl.config({cursor={no_hardware_cursors=0, use_cpu_buffer=0}})"
  "开新渲染调度 + 异步 commit|hl.config({render={new_render_scheduling=true, async_commit=true}})"
  "关可变刷新率 VFR|hl.config({debug={vfr=false}})"
  "未聚焦窗口 fps 15 -> 60|hl.config({misc={render_unfocused_fps=60}})"
  "4K 屏临时降到 1920x1080@120（测像素量假设）|hl.monitor({output=\"HDMI-A-1\", mode=\"1920x1080@120\", position=\"1920x0\", scale=1})"
  "只用笔记本屏（关掉 4K，测混刷假设）|hl.monitor({output=\"HDMI-A-1\", disabled=true})"
)

if [ "${1:-}" = "--list" ]; then
  i=1; for s in "${STEPS[@]}"; do echo "$i) ${s%%|*}"; i=$((i+1)); done; exit 0
fi

echo "提示：先什么都不改，切几次 workspace 记一下『基线卡顿程度』。"
echo -n "准备好了按 Enter 开始... "; read -r _ < /dev/tty

i=1
for s in "${STEPS[@]}"; do
  label="${s%%|*}"; code="${s#*|}"
  echo
  echo "== [$i/${#STEPS[@]}] $label"
  if apply "$code"; then
    if ask "$label"; then
      echo
      echo ">>> 命中！就是这一项。"
      echo ">>> 当前改动保留在运行时（没写进配置文件）。"
      echo ">>> 想固化的话告诉我，我帮你写进 hyprland.lua。"
      echo -n "按 Enter 回滚后继续测试 / Ctrl-C 保持现状: "; read -r _ < /dev/tty
    fi
  fi
  rollback
  i=$((i+1))
done
echo
echo "全部测完，已回滚到 hyprland.lua 的配置。"
