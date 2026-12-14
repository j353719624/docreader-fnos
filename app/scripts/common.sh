#!/usr/bin/env bash
# DocReader 应用公共函数库：路径、解释器定位、进程识别与停止、端口探测。
#
# 由 cmd/main、install_callback、config_callback source。
# install_init / uninstall_init / upgrade_init 执行时 target 目录可能已不存在，
# 不能依赖本文件：那三个脚本各自内嵌了“识别本应用解析进程”的同一判据
# （应用专属包用户名下、命令行含 docreader.main 的 python 进程），修改时必须同步。

set -euo pipefail

APP_NAME="${TRIM_APPNAME:-docreader}"
APP_BASE="/var/apps/${APP_NAME}"
APPDEST="${TRIM_APPDEST:-${APP_BASE}/target}"
PKGVAR="${TRIM_PKGVAR:-/vol2/@appdata/${APP_NAME}}"
PKGETC="${TRIM_PKGETC:-/vol2/@appconf/${APP_NAME}}"

APP_DIR="${APPDEST}"
VENV="${APP_DIR}/venv"
ENV_FILE="${PKGETC}/docreader.env"
LOG_DIR="${PKGVAR}/logs"
ERR_LOG="${LOG_DIR}/docreader.log"
LOG_FILE="${LOG_DIR}/app.log"

umask 027

# 以 root 手工执行时降权到应用用户，行为与飞牛调用（run-as=package）完全一致
if [[ "$(id -u)" == "0" ]]; then
    _run_user="${TRIM_USERNAME:-$(stat -c '%U' "$PKGVAR" 2>/dev/null || true)}"
    _run_user="${_run_user:-docreader}"
    if [[ "$_run_user" != "root" ]] && id "$_run_user" >/dev/null 2>&1; then
        _run_home="$(getent passwd "$_run_user" 2>/dev/null | cut -d: -f6 || true)"
        if [[ -z "$_run_home" || ! -d "$_run_home" ]]; then
            _run_home="$PKGVAR"
        fi
        exec runuser -u "$_run_user" -- env HOME="$_run_home" bash "${BASH_SOURCE[1]}" "$@"
    fi
fi

is_uint() {
    [[ "${1:-}" =~ ^[0-9]+$ ]]
}

log_msg() {
    mkdir -p "$LOG_DIR" 2>/dev/null || true
    printf '%s - %s\n' "$(date '+%F %T')" "$1" >> "$LOG_FILE" 2>/dev/null || true
}

fail() {
    log_msg "ERROR: $1"
    printf '%s\n' "$1" > "${TRIM_TEMP_LOGFILE:-/dev/null}" 2>/dev/null || true
    printf '%s\n' "$1" >&2
    exit 1
}

# ---- 依赖应用：Python 3.12（manifest 里 install_dep_apps 声明，飞牛保证先装）----

find_python312() {
    local c
    for c in /var/apps/python312/target/bin/python3.12 \
             /vol2/@appcenter/python312/target/bin/python3.12 \
             /var/apps/python312/target/bin/python3; do
        if [[ -x "$c" ]]; then
            printf '%s' "$c"
            return 0
        fi
    done
    return 1
}

# ---- 已保存的设置 ----

env_get() {
    local value=""
    if [[ -f "$ENV_FILE" ]]; then
        value="$({ sed -n "s/^$1=//p" "$ENV_FILE" 2>/dev/null || true; } | head -n 1)"
    fi
    printf '%s' "$value"
}

load_env() {
    DOCREADER_PORT="$(env_get DOCREADER_PORT)"
    DOCREADER_PORT="${DOCREADER_PORT:-50051}"
}

save_env() {
    mkdir -p "$PKGETC" 2>/dev/null || true
    (
        umask 077
        printf 'DOCREADER_PORT=%s\n' "$1" > "$ENV_FILE"
    )
}

# ---- 进程 ----

service_owner() {
    if [[ "$(id -u)" == "0" ]]; then
        stat -c '%u' "$PKGVAR" 2>/dev/null || true
    else
        id -u
    fi
}

service_pids() {
    local owner pid
    owner="$(service_owner)"
    if [[ -n "$owner" && "$owner" != "0" ]]; then
        pgrep -u "$owner" -f "docreader\.main" 2>/dev/null || true
    fi
}

is_running() {
    [[ -n "$(service_pids)" ]]
}

# 结束本应用全部解析进程并确认退出
stop_service() {
    local timeout="${1:-30}" i=0
    [[ -n "$(service_pids)" ]] || return 0
    service_pids | xargs -r kill 2>/dev/null || true
    while (( i < timeout )) && is_running; do
        sleep 1
        i=$((i + 1))
    done
    if is_running; then
        log_msg "进程未在 ${timeout} 秒内退出，强制结束"
        service_pids | xargs -r kill -9 2>/dev/null || true
        sleep 1
    fi
    ! is_running
}

# ---- 端口 ----

port() {
    printf '%s' "${DOCREADER_PORT:-50051}"
}

port_in_use() {
    [[ -n "$(ss -Hltn 2>/dev/null | awk -v p=":$(port)" '$4 ~ p"$"' || true)" ]]
}

# 等待端口被监听。参数：$1 超时秒数
wait_ready() {
    local timeout="${1:-60}" i=0
    while (( i < timeout )); do
        if port_in_use && is_running; then
            return 0
        fi
        sleep 1
        i=$((i + 1))
    done
    return 1
}

# 把 venv 指向当前实际存在的 python3.12 解释器（依赖应用升级/路径变化时自愈）
repair_venv() {
    local pybin="$1" cfg="$VENV/pyvenv.cfg"
    [[ -x "$pybin" ]] || fail "Python 3.12 解释器不可执行：$pybin"
    if [[ -f "$cfg" ]]; then
        sed -i "s|^home = .*|home = $(dirname "$pybin")|" "$cfg"
    fi
    ln -sfn "$pybin" "$VENV/bin/python"
    ln -sfn "$VENV/bin/python" "$VENV/bin/python3"
    ln -sfn "$VENV/bin/python" "$VENV/bin/python3.12"
    "$VENV/bin/python" -c "import sys" >/dev/null 2>&1 || fail "虚拟环境无法使用该解释器（Python 版本不匹配？需 3.12）"
}
