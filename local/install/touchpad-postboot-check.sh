#!/bin/bash
# 开机后自检：触摸板是否挂在 RMI4 上（内核升级后 DKMS 失败会静默回落 PS/2）。
# 不在 RMI4 上时尝试恢复一次；仍失败则记录错误并提醒。
set -u
LOG=/var/log/touchpad-dkms.log
log() { printf '%s [postboot] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }

on_rmi4() { grep -qE "rmi4-0[0-9]/input0" /proc/bus/input/devices; }

for _ in $(seq 1 40); do on_rmi4 && break; sleep 0.5; done
if on_rmi4; then log "RMI4 OK"; exit 0; fi

log "触摸板不在 RMI4 上，尝试恢复"
/usr/local/bin/touchpad-recover >>"$LOG" 2>&1
sleep 1
on_rmi4 && { log "恢复成功"; exit 0; }

log "错误：触摸板仍为 PS/2 回落，请检查 dkms status 与 $LOG"
logger -p daemon.err -t touchpad-postboot "触摸板回落 PS/2：DKMS 可能未为新内核编译，见 $LOG"
# 尝试给当前图形会话弹通知（失败不影响）
for bus in /run/user/*/bus; do
	uid=$(basename "$(dirname "$bus")")
	runuser -u "$(id -un "$uid" 2>/dev/null)" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" \
		notify-send -u critical "触摸板回落 PS/2" "DKMS 模块可能未为新内核编译：thinkpad-t14-amd-touchpad-check" 2>/dev/null || true
done
exit 0
