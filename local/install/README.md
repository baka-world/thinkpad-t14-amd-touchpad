# 换系统 / 重装后如何恢复这套配置

## 先说结论：和上游有区别，区别就在这三处

| 组件 | 上游（原生内核） | 我们这里 |
|---|---|---|
| `psmouse` | 白名单里**没有** `LEN2064`（实测原生模块该字符串计数 = 0） | DKMS 版加了 `LEN2064`（patch 0005）→ 才会尝试 InterTouch |
| `i2c-piix4` | 只有旧的 `_SB.ASFC` 平台设备引用（本机 `_CRS` 存在时无法绑定），**没有** Host Notify 实现 | DKMS patch 0001：通过 AMD FCH ASF target block 提供 `I2C_FUNC_SMBUS_HOST_NOTIFY` |
| `rmi_smbus` | 无 resume 后 settle 处理 | DKMS patch 0002（300ms settle，修 suspend/resume 后 80Hz/首触跳变） |
| 配置 | 无 | `/etc/modprobe.d/thinkpad-t14-amd-touchpad.conf`：`softdep i2c_piix4 post: rmi_smbus` |

其余全部是标准组件（`rmi_core`、输入子系统、libinput、GNOME），没有我们自己的驱动逻辑。
所以**换系统后触摸板不会坏**，只是会退回 PS/2（约 80Hz 单指 / 40Hz 双指、手势丢帧），
手感明显变差——要恢复 RMI4 就要重建上面三个模块。

## Debian / Ubuntu（一条命令）

```sh
git clone https://github.com/baka-world/thinkpad-t14-amd-touchpad
cd thinkpad-t14-amd-touchpad
git checkout attn-recovery          # 或 master（上游没有 local/ 但包内容一样）
sudo local/install/install.sh
sudo reboot
thinkpad-t14-amd-touchpad-check     # 期望：input device is on the RMI4 transport
```

脚本做的事：装 `dkms` + `linux-headers-$(uname -r)` → 把源码拷到
`/usr/src/thinkpad-t14-amd-touchpad-<ver>` → `dkms add/build/install` → 装
modprobe 配置 → `depmod` → 装 `thinkpad-t14-amd-touchpad-check` 和
`touchpad-recover` → `update-initramfs`。

## 其它发行版

| 发行版 | 做法 | 注意 |
|---|---|---|
| Arch / Manjaro | `cd packaging/arch && makepkg -si`（或 AUR 包） | 需要 `linux-headers` |
| Fedora | 天真地用 DKMS 不行：Fedora 的 `psmouse` 是**内建**（`CONFIG_MOUSE_PS2=y`），DKMS 版无法覆盖 | 必须加内核参数 `psmouse.synaptics_intertouch=1`；`i2c-piix4`、`rmi_smbus` 仍走 DKMS |
| 其它 | 按 Debian 流程，只要 `dkms` 与内核 headers 存在 | 内核源码系列差异大时 patch 可能打不上（包内源是 7.2.9 血缘） |

## 三个必须知道的坑

1. **Secure Boot**：DKMS 模块未签名，开启 Secure Boot 的内核会拒绝加载 →
   要么关掉 Secure Boot，要么注册 DKMS 的 MOK（`mokutil --import /var/lib/dkms/mok.pub`）。
2. **内核升级**：装了 `linux-headers-amd64` 这类元包后 DKMS 会自动重编；
   重编失败会**静默回落 PS/2** → 升级后务必跑一次 `thinkpad-t14-amd-touchpad-check`。
3. **快速三指滑动的楔死问题依然存在**（见仓库 `local/findings/`）：换系统不会消失。
   建议同时把 `touchpad-recover` 绑个键盘快捷键，或装 `local/install/guard.sh`
   （监听内核日志自动恢复，只覆盖“有日志型”故障）。

## 内核升级后自动重编 + 开机自检（推荐一起装）

`install.sh` 会装两个钩子：

| 文件 | 作用 |
|---|---|
| `/etc/kernel/postinst.d/zz-touchpad-dkms-autoinstall`（并在 `header_postinst.d` 建同名软链） | 内核安装/升级后，为**新内核**检查 headers、必要时 `dkms install`，全过程写 `/var/log/touchpad-dkms.log`。`TOUCHPAD_AUTO_HEADERS=1`（默认）时缺 headers 会尝试 `apt-get install linux-headers-<ver>` |
| `touchpad-postboot-check.service` | 开机后 20 秒内确认触摸板在 RMI4 上；不在就尝试 `touchpad-recover` 一次，仍失败则写错误日志 + 桌面通知（“触摸板回落 PS/2，DKMS 可能未为新内核编译”） |

日志都在 `/var/log/touchpad-dkms.log`：

```
2026-12-02 23:16:17 [7.3.6+deb14-amd64] 已安装，无需重编
2026-12-02 23:16:29 [postboot] RMI4 OK
```

> 注意：DKMS 自带的 `/etc/kernel/postinst.d/dkms` 仍会先跑；我们的钩子以 `zz-` 前缀排在它之后，
> 起“校验 + 兜底重编 + 记录”的作用，重复执行无副作用。

## 迁移清单（最小集合）

```
~/touchpad-fix/HANDOFF.md          # 全部背景与结论
fork 仓库（attn-recovery 分支）     # 可重装的包 + local/ 资料
/usr/local/bin/touchpad-recover    # 卡死恢复（也可从 fork 里取）
```

新系统上只需要：`dkms` + `linux-headers-$(uname -r)` + 本仓库 → `install.sh` → reboot。
