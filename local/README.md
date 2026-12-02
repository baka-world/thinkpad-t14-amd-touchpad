# 我们的修复分支（baka-world fork）

中文摘要：这是 `orospakr/thinkpad-t14-amd-touchpad` 的 fork，用来放我们在这台
**ThinkPad T14 Gen 1 AMD (20UDA00MCD)** 上做的排查、复现数据和候选修复。
上游 `master` 未改动；所有内容都在 `local/` 下，避免和上游打包布局冲突。

---

## TL;DR (English)

We run the upstream DKMS package on a **T14 Gen 1 AMD (20UD, LEN2064)** with a
**swapped glass touchpad (X1 Carbon FRU 01LX660, reports `TM3471-010`)**, and we
hit a failure the package does not cover:

> A burst of **3-finger swipe gestures** makes the pad stop answering **every**
> RMI4 block transfer (`-ENXIO` / `-6`). The input device stays registered, the
> ASF interrupt counter freezes, and no error is logged in the silent variant.
> Recovery is only possible by re-probing `psmouse` over PS/2 (which resets the
> pad). Reported upstream as [issue #8](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/8).

This branch contains:

| Path | What |
|---|---|
| `local/findings/` | Evidence: dmesg of a wedge, IRQ sampling of a failing session, timing numbers |
| `local/patches/0008-f12-read-data1-7.3.6.patch` | Backport of upstream `dtor/input next` commits `42bc50566b2f` + `fe2e50858b5d` (Dmitry Mikushin): read only F12 Data1 on attention (79 B / 3 reads / ~17 ms → 32 B / 1 read / ~7 ms) |
| `local/patches/RFC-attn-recovery-v3.patch` | **Negative result, do not load.** Our attention-recovery attempt: works up to the recovery step, but the synchronous `i2c_unregister_device()` from the rmi4 work deadlocks the machine (see `local/findings/negative-results.md`) |
| `local/build/` | Scripts to build the two rmi4 modules against the running kernel's headers and to load/revert them for A/B testing |

## 为什么问题值得单独处理

1. 上游内核在 attention 读失败时**只打印一行 `Failed to read irqs` 就返回**，
   没有重试、没有复位、也不通知传输层（`rmi_driver.c: rmi_process_interrupt_requests()`）。
2. `rmi_smbus.c: rmi_smb_reset()` 的注释明确写着：真正的复位必须由 PS/2 侧完成。
   所以“自愈”不可能只在 rmi4 里完成，必须和 `psmouse` 协作。
3. 这台机器的 Host Notify 是 **patch 0001 自己造的**（AMD FCH ASF target block），
   上游缺失这一点见 kernel bugzilla #213879（2021 年开至今 NEW）。

## 复现（本机 3/3）

```sh
# requirement: package installed, pad on RMI4 (`grep Phys /proc/bus/input/devices`)
# then swipe three fingers left/right as fast as possible for a few seconds
```

失败特征（任一）：

- `rmi4_physical rmi4-00: Failed to read irqs, code=-6` 后不再有任何输入
- 无日志，但 `grep piix4-asf /proc/interrupts` 停止增长
- `sudo i2cget -y -f 10 0x2c` 仍返回 `0x00`（SMBus read-byte 通，RMI4 块传输全 NAK）

恢复（1~2 秒，多次验证）：

```sh
sudo sh -c 'echo serio1 > /sys/bus/serio/drivers/psmouse/unbind'
sudo sh -c 'echo serio1 > /sys/bus/serio/drivers/psmouse/bind'
```

## 我们试过什么（与结论）

| 尝试 | 结果 |
|---|---|
| 只做 `serio_rescan()`（v1） | 恢复链跑通（~0.7 s），但 psmouse 的 companion 移除是异步的，重新 probe 撞 `-EEXIST` → 回落 PS/2 |
| 在 work 里轮询 F01 attention 并分发（v2） | **内核 Oops**：`RIP: 0x0`，`handle_nested_irq` 调用未注册的 thread_fn |
| 只读探针 + 同步 `i2c_unregister_device()`（v3） | **整机硬锁**（上游注释已警告：companion 移除不能在持锁路径同步做） |
| 主传输 re-arm（`i2cget`）| ASF slave 侧确实被重新 arm（多 1 次 spurious IRQ），但板子仍不应答 → 复位必须打到板子 |

详见 `local/findings/negative-results.md`。

## 方向（未验证）

- **首选**：`0008`（减少每次 attention 的传输长度 → 缩短与 ASF 通知的冲突窗口），
  加上一个**只做 `serio_rescan()`、带延迟重试**的恢复路径：第一次 rescan 可能因
  companion 尚未移除而落到 PS/2，1.5 s 后第二次 rescan 即可回到 SMBus —— 全程
  异步、不碰 i2c core、不在 work 里分发中断。
- **不建议**：任何形式的同步设备注销、或在 rmi4 work 里读 attention 状态分发中断。

## 注意：源码血缘

本 fork 的 `drivers/` 仍是上游内容（基于 `KERNEL_SOURCE=v7.2.9`）。在 7.3.6 内核上，
DKMS 重编的 `psmouse` 会盖掉 7.3.6 对该文件的上游改动（`psmouse-base.c` 与 v7.3 有
12 个 hunk / 80 行差异，含 `protocol_handler` NULL 保护、`guard(serio_pause_rx)`、
重写过的 PNP-ID 匹配）。这一点已在上游 issue 中提及，长期应由
`tools/refresh-sources.sh v7.3.6` 解决。
