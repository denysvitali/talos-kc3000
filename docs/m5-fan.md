# GMKtec M5 PLUS fan telemetry

Use the digest for **k2-fan-sha-…** only for a hardware trial. It carries
the K2 extensions and the KC3000 fix. Only this signed profile sets
`gmktec_m5.enabled=1`. The plain K2 and generic images leave the probe off.

The built-in hwmon driver requires an exact GMKtec / M5 PLUS / M5 PLUS 1.03
DMI match. It reserves ports 0x4e–0x4f during each transaction and checks for
an IT5570E. It writes configuration-mode and address selectors to read the
[community register map](https://github.com/huynhduc9905/gmktec-m5-fan-control/tree/405a992b49588bba6ca2c5f928aea14a51608cc6).
It never writes EC data, changes the curve or exposes a writable control.
The EC continues regulating the fan. Do not run another EC utility concurrently.
Port reservation does not coordinate firmware access. This is an experimental
interface with one observed channel. Its physical fan is unconfirmed.

## Trial

Test on matching disposable hardware first. Keep the previous K2 image and
console recovery available. Follow the [K2 checks](k2.md) before any rollout.
Confirm Secure Boot, the extensions and the NVMe quirk again after boot.

Run the following on the admin workstation with NODE set to the trial address.

```bash
talosctl -n "${NODE:?}" dmesg | grep gmktec_m5
talosctl -n "$NODE" ls /sys/class/hwmon
```

Read the name for each listed hwmon number. With the matching number set,
the following Bash commands read a snapshot.

```bash
h=/sys/class/hwmon/hwmon${N:?set N to the hwmon number}
if [[ $(talosctl -n "$NODE" read "$h/name") == gmktec_m5 ]]; then
  for attr in fan1_input pwm1 curve_level; do
    printf '%s ' "$attr"
    talosctl -n "$NODE" read "$h/$attr"
  done
fi
```

Expect RPM, duty (0–255) and firmware level (1–6). Samples are cached for
one second. No device can mean a disabled profile, unsupported firmware,
a busy port, or an invalid initial sample. Check dmesg before drawing
conclusions. A missing sensor does not mean a stopped fan.

Find the exported chip with `node_hwmon_chip_names{chip_name="gmktec_m5"}`.
Then filter `node_hwmon_fan_rpm` and `node_hwmon_pwm` by that chip and node.
The custom curve level is available through sysfs. Compare readings with
CPU and SSD temperatures during idle and normal workloads. Verify RPM
against a physical observation before assigning this channel to either fan.
Keep automatic control and thermal protections enabled.

## Local build

Follow the [K2 local verification steps](k2.md) using a fresh output
directory. Add the fifth argument to the signing command.

```bash
scripts/sign.sh "$assets" /encrypted/talos-keys "$out" profiles/k2-v1.14.7.lock k2-fan
```
