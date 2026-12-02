# Negative results: three attempts at kernel-side self-healing

All three were built from pristine linux-7.3.6 sources against the running
kernel's headers and loaded with `insmod` (see `local/build/`). All were
reverted; the machine currently runs the stock/DKMS modules.

Summary table, details below.

| Version | Idea | Outcome |
|---|---|---|
| v1 | attention read failure → re-enable F01 irq mask + `rmi_driver_reset_handler()`, 500 ms later → `xport->ops->recover()` → `serio_rescan()` | recovery chain runs (~0.7 s), but psmouse removes the SMBus companion asynchronously, so the immediate re-probe fails with `-EEXIST` and the pad falls back to PS/2 (degraded but usable) |
| v2 | v1 + 20 ms poll of F01 attention dispatched from a work item, plus synchronous companion removal to kill the `-EEXIST` | **kernel Oops**: `RIP: 0x0`, `handle_nested_irq` → `rmi_process_interrupt_requests` → `rmi_attn_poll`; `modprobe -r psmouse` then stuck in D state |
| v3 | drop the event polling, add a read-only liveness probe (F01 query, 1 byte, every 250 ms), keep the synchronous companion removal | probe itself is harmless, but the synchronous `i2c_unregister_device()` **hard-locks the machine** (no log at all) |

## v1: `-EEXIST` fallback

```
[ 2748.891959] rmi4_physical rmi4-01: Failed to read irqs, code=-6
[ 2748.995898] rmi4_physical rmi4-01: attention read failed, re-enabling interrupts
[ 2749.563928] rmi4_physical rmi4-01: device stopped raising attention, resetting
[ 2749.563943] psmouse serio1: synaptics: resetting device after attention failure
[ 2750.535428] psmouse serio1: synaptics: Trying to set up SMBus access
[ 2750.539297] sysfs: cannot create duplicate filename '/devices/.../i2c-10/10-002c'
[ 2750.539790] i2c i2c-10: Failed to register i2c client rmi4_smbus at 0x2c (-17)
[ 2750.539799] psmouse serio1: synaptics: SMbus companion is not ready yet
[ 2750.666851] input: SynPS/2 Synaptics TouchPad as .../serio1/input0
```

`psmouse_smbus_disconnect()` only *schedules* the companion removal
(`psmouse_smbus_wq`), while `serio_rescan()` re-probes synchronously in the same
serio workqueue → the name is still taken.

## v2: Oops in the nested IRQ dispatcher

```
BUG: kernel NULL pointer dereference, address: 0000000000000000
#PF: supervisor instruction fetch in kernel mode
Workqueue: events rmi_attn_poll [rmi_core]
RIP: 0010:0x0
Call Trace:
 handle_nested_irq+0x9a/0x100
 rmi_process_interrupt_requests+0x87/0x1a0 [rmi_core]
 rmi_attn_poll+0x71/0x90 [rmi_core]
```

Polling the F01 attention register from a work item can dispatch a nested IRQ
whose `thread_fn` has not been registered yet (window between
`rmi_driver_set_irq_bits()` and the function driver's `request_threaded_irq()`).
Dispatching attention from a work item is therefore not safe in general.

## v3: hard lock

The only difference to v1/v2 in the recovery path is that the companion is
removed synchronously:

```
rmi_attn_reset (system_long_wq)
  → synaptics_smbus_recover
    → psmouse_smbus_remove_companion      (i2c_unregister_device, synchronous)
      → rmi_smbus_remove → rmi_unregister_transport_device → device_unregister
        → rmi_driver_remove (cancel_delayed_work_sync …)
      → notifier: psmouse_smbus_detach_i2c_client (psmouse_smbus_mutex)
      → serio_rescan → serio_disconnect_port → psmouse_disconnect
        (psmouse_mutex, plus tearing down the F03 TrackPoint child serio)
```

`psmouse-smbus.c` already documents that companion removal must be done from a
separate thread to avoid deadlocking with the trackstick. Making it synchronous
from the rmi4 work item deadlocks the machine with no output at all.

## What this implies for the fix

- the recovery must **not** synchronously unregister the i2c client,
- it must **not** read/dispatch attention from a work item,
- the only reliable "reset" is `psmouse` re-probing over PS/2 (`serio_rescan()`),
- because psmouse removes the companion asynchronously, an immediate re-probe can
  lose the race → a **delayed retry** of the rescan (e.g. 1.5 s later) is the
  low-risk way to land back on SMBus.
