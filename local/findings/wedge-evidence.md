# Evidence collected on 2026-12-02

Hardware: LENOVO 20UDA00MCD (T14 Gen 1 AMD), Ryzen 7 PRO 4750U, BIOS R1BET87W (1.56),
Debian testing, kernel `7.3.6+deb14-amd64`, package `thinkpad-t14-amd-touchpad 0.2.4`.
Touchpad: swapped X1 Carbon glass pad, FRU 01LX660, reports `TM3471-010`,
fw id 2867793, package 2559.0001, bootloader V8.5; ACPI PNP id is `LEN2064`.

## 1. Wedge while F12/attention survives (the "noisy" variant)

`i2c-piix4.c` dynamic debug on, swipe burst running. This is the moment it died:

```
[  575.428296] i2c i2c-10: ASF Host Notify from 0x2c: 58 00 00
[  575.428440] i2c i2c-10: Transaction (pre):  CNT=14, CMD=06, ADD=59, DAT0=0f, DAT1=00
[  575.429572] i2c i2c-10: Transaction (post): CNT=14, CMD=06, ADD=59, DAT0=02, DAT1=00
...
[  577.882537] i2c i2c-10: ASF Host Notify from 0x2c: 58 00 00
[  577.882801] i2c i2c-10: Transaction (pre):  CNT=14, CMD=06, ADD=59, DAT0=0f, DAT1=00
[  577.883344] i2c i2c-10: Error: no response!
[  577.883374] i2c i2c-10: Transaction (post): CNT=14, CMD=06, ADD=59, DAT0=0f, DAT1=00
[  577.885574] rmi4_physical rmi4-00: Failed to read irqs, code=-6
```

After that line: no `ASF:` message at all (so the `receive bank stuck full,
resetting slave` path is not reached), no `nobody cared`, no i2c timeout.

## 2. IRQ accounting of a failing session

`local/findings/irq-sample-failing-session.log` (0.4 s sampling, `piix4-asf` + `/proc/irq/7/spurious`):

```
window 95 s:  piix4-asf +5042  (53.1/s)
              spurious  +5042  (every IRQ on that vector was accounted spurious)
max spurious observed: 5240
then: counter frozen, no further interrupts at all
```

i.e. right before the wedge the ASF vector was already firing without any
message to deliver — consistent with the target/notification path being in a
degraded state before it dies completely.

## 3. Post-mortem probes while wedged

```
$ sudo i2cget -y -f 10 0x2c          # plain SMBus read byte
0x00                                  # pad answers: link is not dead

$ sudo i2cget -y 10 0x2c 0x00         # register-addressed read
Error: Could not set address to 0x2c: Device or resource busy   # rmi4 owns the client

$ cat /sys/bus/rmi4/devices/rmi4-00/{product_id,firmware_id,package_id}
TM3471-010 / 2867793 / 2559.0001      # i2c client still bound, no errors

$ grep piix4-asf /proc/interrupts     # frozen (e.g. 27093, 32374, 3862, ...)
$ dmesg | grep -c 'nobody cared'      # 0
```

So: host → pad transfers still work over the simple SMBus read-byte path, pad →
host Host Notify is dead, and the RMI4 block transfers are NAKed. Only a pad
reset over PS/2 brings it back.

## 4. Recovery matrix (all tested on this unit)

| Action | Result |
|---|---|
| Plain SMBus read byte (`i2cget -y -f 10 0x2c`) | returns 0x00, costs exactly one extra spurious IRQ, **pad stays dead** |
| Register-addressed read | `-EBUSY` (rmi4 holds the i2c client) |
| `echo 1 > /sys/bus/serio/devices/serio1/rescan` | attribute does not exist on this kernel |
| **`psmouse` unbind/bind of serio1** | **revives**: `rmi4_smbus 10-002c: registering SMbus-connected sensor`, pad back on RMI4 in 1–2 s |
| `systemctl suspend` / reboot | also works (full re-init) |
