# Patches in this directory

| Patch | Status | Notes |
|---|---|---|
| `0008-f12-read-data1-7.3.6.patch` | **candidate, untested on hardware** | Manual rebase of upstream `dtor/input next` commits `42bc50566b2f` ("f12: read only the object data on attention") and `fe2e50858b5d` ("f12: pass Data1-relative size to process_objects") by Dmitry Mikushin, onto linux-7.3.6 sources. Reads only F12 Data1 on attention instead of the whole 79-byte packet: 3 block reads / ~17.4 ms → 1 block read / ~7.3 ms per frame. Applied by `../build/build.sh`. |
| `RFC-attn-recovery-v3.patch` | **do not load — hard-locks the machine** | Our attention-recovery attempt (rmi4 core + rmi_smbus transport op + psmouse recover helper). Kept as evidence: the synchronous `i2c_unregister_device()` in the recovery path deadlocks the machine. See `../findings/negative-results.md`. |
| not present yet | planned | A rescan-only recovery: on consecutive attention read failures call `serio_rescan()` (asynchronous), and retry the rescan ~1.5 s later if the pad ended up on PS/2 (the companion removal that `psmouse_smbus_disconnect()` schedules is asynchronous, which is why an immediate re-probe hits `-EEXIST`). No i2c unregister, no attention dispatch from a work item. |

All patches target **upstream linux-7.3.6 sources** (`drivers/input/rmi4/...`),
not this package's carried 7.2.9-era copies, because the recovery/backport work
was developed and built against the running kernel's headers.
