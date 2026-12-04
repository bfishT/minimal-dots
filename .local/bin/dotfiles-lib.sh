#!/usr/bin/env bash
# =============================================================================
# dotfiles-lib.sh —— dotsave / dotrestore / dotapps 共用的小库
# -----------------------------------------------------------------------------
# 数据源只有一个：$HOME/.config/dotfiles/apps.conf（随仓库备份）
# 本文件被 source，不单独执行。
# =============================================================================

DOT_APPS_CONF="${DOT_APPS_CONF:-$HOME/.config/dotfiles/apps.conf}"

if ((BASH_VERSINFO[0] < 4)); then
  printf '需要 bash >= 4（macOS: brew install bash，并把 /opt/homebrew/bin 放到 PATH 前面）\n当前: %s\n' "$BASH_VERSION" >&2
  exit 1
fi

dot_info() { printf '==> %s\n' "$*"; }
dot_ok()   { printf '  ok %s\n' "$*"; }
dot_warn() { printf '  !! %s\n' "$*" >&2; }
dot_die()  { printf '  xx %s\n' "$*" >&2; exit 1; }

# 当前平台：linux | macos（DOT_OS 可覆盖，便于测试）
dot_os() {
  case "${DOT_OS:-$(uname -s)}" in
    Darwin|darwin|macos) echo macos ;;
    *)                   echo linux ;;
  esac
}

# GNU stat(-c) / BSD stat(-f) 通吃
dot_stat_size() { stat -f%z "$1" 2>/dev/null || stat -c%s "$1"; }

# 解析 apps.conf -> DOT_APP_NAMES / DOT_APP_OS[name] / DOT_APP_PATHS[name]
# 先把行尾 \ 的续行拼成一行（awk），再逐行解析
# 清单本身不在盘上时（首次 clone / 只还原了别的 app），从仓库 HEAD 读
# 注意：awk 输出的行里已不含注释，变量仍用 read 切分
dot_apps_load() {
  local line name os paths src="$DOT_APPS_CONF"
  if [[ ! -r "$src" ]]; then
    if [[ -d "$HOME/.dotfiles" ]] \
       && git --git-dir="$HOME/.dotfiles" cat-file -e HEAD:.config/dotfiles/apps.conf 2>/dev/null; then
      src="$(mktemp)"
      git --git-dir="$HOME/.dotfiles" show HEAD:.config/dotfiles/apps.conf >"$src"
      dot_warn "本机没有 apps.conf，用仓库 HEAD 里的版本（dp: $src）"
    else
      dot_die "找不到 app 清单: $DOT_APPS_CONF（可先 dotrestore --apps scripts）"
    fi
  fi
  # 注意：必须先 declare -A 再 =()，否则会被当成索引数组，$name 一律落到 index 0
  unset DOT_APP_OS DOT_APP_PATHS
  declare -gA DOT_APP_OS=() DOT_APP_PATHS=()
  DOT_APP_NAMES=()

  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"                                   # 去注释
    line="$(printf '%s' "$line" | sed 's/[[:space:]]*$//')"
    [[ -z "$line" ]] && continue
    read -r name os paths <<<"$line"          # 最后一个变量吃掉其余部分
    [[ -z "$paths" ]] && continue
    DOT_APP_NAMES+=("$name")
    DOT_APP_OS["$name"]="$os"
    DOT_APP_PATHS["$name"]="$paths"
  done < <(
    awk '{ while (sub(/\\[[:space:]]*$/, "")) { if ((getline nxt) <= 0) break; $0 = $0 " " nxt } print }' \
      "$src"
  )
}

# app 的平台是否匹配本机
dot_app_os_match() {
  local os="${DOT_APP_OS[$1]:-all}"
  [[ "$os" == all || "$os" == "$(dot_os)" ]]
}

# app 的路径（每行一个，供 caller 展开）
dot_app_paths() { printf '%s\n' ${DOT_APP_PATHS[$1]}; }

# app 在本机是否"已启用"：任一路径存在
dot_app_present() {
  local p
  for p in ${DOT_APP_PATHS[$1]}; do
    [[ -e "$HOME/$p" || -L "$HOME/$p" ]] && return 0
  done
  return 1
}

# 解析 --apps 参数（all | a,b,c）-> DOT_SEL_NAMES
# $1 为空时：本平台 + 本机已存在 的全部 app
dot_apps_resolve() {
  local spec="$1" a
  DOT_SEL_NAMES=()
  if [[ -z "$spec" ]]; then
    for a in "${DOT_APP_NAMES[@]}"; do
      dot_app_os_match "$a" || continue
      dot_app_present "$a"  || continue
      DOT_SEL_NAMES+=("$a")
    done
    return 0
  fi
  if [[ "$spec" == all ]]; then
    for a in "${DOT_APP_NAMES[@]}"; do
      dot_app_os_match "$a" || continue
      DOT_SEL_NAMES+=("$a")
    done
    return 0
  fi
  local IFS=,
  for a in $spec; do
    a="${a// /}"
    [[ -z "$a" ]] && continue
    [[ -n "${DOT_APP_PATHS[$a]:-}" ]] || dot_die "未知 app: $a（用 dotapps 看可用名字）"
    dot_app_os_match "$a" || dot_warn "app '$a' 平台是 ${DOT_APP_OS[$a]}，与当前平台 $(dot_os) 不符（仍按你指定的执行）"
    DOT_SEL_NAMES+=("$a")
  done
  ((${#DOT_SEL_NAMES[@]})) || dot_die "--apps 没有解析出任何 app"
}

# 选中 app 的路径并集 -> DOT_SCOPE（相对 $HOME，去重、保持声明顺序）
dot_scope_build() {
  local a p seen=" "
  DOT_SCOPE=()
  for a in "${DOT_SEL_NAMES[@]}"; do
    for p in ${DOT_APP_PATHS[$a]}; do
      [[ "$seen" == *" $p "* ]] && continue
      seen="$seen$p "
      DOT_SCOPE+=("$p")
    done
  done
}

# 文件 $1（相对路径）是否落在本次 scope 内
dot_in_scope() {
  local f="$1" p
  for p in "${DOT_SCOPE[@]}"; do
    [[ "$f" == "$p" || "$f" == "$p"/* ]] && return 0
  done
  return 1
}
