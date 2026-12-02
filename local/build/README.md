# Building and A/B testing the rmi4 modules

```sh
./build.sh                 # download linux-7.3.6, apply 0008, build rmi_core + rmi_smbus
sudo ./load.sh             # load them next to the DKMS i2c-piix4 + psmouse
sudo ./revert.sh           # back to stock/DKMS modules (or just reboot)
```

`KSRC=7.3.6` selects the upstream release the running kernel is based on; keep it
in sync with `uname -r`. The build needs `linux-headers-$(uname -r)`.

**Do not load `../patches/RFC-attn-recovery-v3.patch`** — that one hard-locks the
machine (see `../findings/negative-results.md`). It is kept only as evidence.

## Suggested protocol for the swipe-burst test

1. Unplug USB storage (an exFAT I/O stall can freeze the desktop and be mistaken
   for a touchpad wedge).
2. `./build.sh && sudo ./load.sh`, confirm RMI4 with
   `grep Phys /proc/bus/input/devices`.
3. Sample while testing, logging to disk (not /tmp):
   ```sh
   while :; do
     printf '%s %s %s\n' "$(date +%H:%M:%S.%2N)" \
       "$(grep piix4-asf /proc/interrupts | awk '{s=0;for(i=2;i<=NF-3;i++)s+=$i;print s}')" \
       "$(awk '/count/{print $2}' /proc/irq/7/spurious)" >> ~/irq_test.log
     sleep 0.2
   done
   ```
4. Swipe three fingers left/right as fast as possible; note whether the cursor
   ever stops, and for how long.
5. Compare `piix4-asf` rate and spurious fraction against
   `../findings/irq-sample-failing-session.log` (failing session: 53 IRQ/s, all
   accounted spurious, then frozen).
