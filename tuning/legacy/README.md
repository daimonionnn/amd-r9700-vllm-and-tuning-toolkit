# Legacy: sysfs overdrive scripts

> **Use [LACT](https://github.com/ilya-zlobintsev/LACT) instead on a desktop.** It sets the same
> overdrive values per card, persists them and re-applies them at boot. These scripts write the
> `amdgpu` sysfs nodes directly. They remain for machines without LACT (headless servers,
> containers) and for reproducing older benchmark runs that name a `tune_r9700*.sh` preset.
> See [../README.md](../README.md) for the current workflow.

- `amd_radeon_rdna_tuning.sh` — generic tuner for any RDNA card (no limits unless asked).
- `tune_r9700.sh`, `tune_r9700_max.sh`, `tune_r9700_quiet.sh` — R9700 presets wrapping it.
- `r9700-tune.service` — systemd unit that runs `tune_r9700.sh` at boot.
- `force_pcie_link.sh`, `force-pcie-link.service` — retrain a PCIe root port to a higher speed.
  Written for the old B450 board, whose BIOS held the second card at Gen1 x4; not needed on Z890.
  See [../../docs/dual-gpu-bifurcation-notes.md](../../docs/dual-gpu-bifurcation-notes.md).

All of them accept the repo-wide `--gpus` selector (see the root README).

## Default behavior (tune_r9700.sh)

Running `tune_r9700.sh` with no extra arguments calls the generic script and applies:

- memory clock max: `1350 MHz`
- undervolt offset: `-75 mV`
- board power cap: `300 W`
- fan curve: ramping 25% → 50% (see table below)
- GPU core clock max: unchanged

> **Note:** Memory OC works: **1350 MHz** gives +3 % decode and **1400 MHz** gives +5 %
> (real UCLK as set, prefill unchanged). Measure the clock with `amd-smi metric -c`, not `rocm-smi`, which cannot show
> overdriven clocks. The older "capped / slower" verdict was that measuring error.
> Both cards run 1400. 1500 crashed a card, so go up in small steps.
>
> The undervolt **does** help on a card that is power-limited at 300 W: −120 mV gives
> +6–9 % prefill on both current cards. It did not help in May and June, but only
> because a defective cooler kept the card thermally limited.
>
> The script's −75 mV default is conservative. Both current cards run −120 mV (set via
> LACT), and runtime PM must be off for the offset to apply. See
> [docs/r9700-oc-uv-findings.md](../../docs/r9700-oc-uv-findings.md).

## Usage

Show current state:

```bash
sudo ./tuning/legacy/tune_r9700.sh --status
```

Apply the requested defaults:

```bash
sudo ./tuning/legacy/tune_r9700.sh
```

Apply defaults and also change max GPU core clock:

```bash
sudo ./tuning/legacy/tune_r9700.sh --core-clock-max 2550
```

Target a specific card:

```bash
sudo ./tuning/legacy/tune_r9700.sh --pci-id 0000:07:00.0
```

## More examples

```bash
# Tune both R9700s with the max-performance profile
sudo ./tuning/legacy/tune_r9700_max.sh

# Tune only the second R9700
sudo ./tuning/legacy/tune_r9700_max.sh --gpus 1
```

Dry run:

```bash
sudo ./tuning/legacy/tune_r9700.sh --dry-run
```

Reset overdrive values back to driver defaults:

```bash
sudo ./tuning/legacy/tune_r9700.sh --reset
```

Set fan to a fixed speed (e.g. 35%):

```bash
sudo ./tuning/legacy/tune_r9700.sh --fan-speed-pct 35
```

Set a custom 5-point fan curve (temp °C → speed %):

```bash
sudo ./tuning/legacy/tune_r9700.sh --fan-curve "25 25 50 30 70 34 85 37 100 40"
```

Fan control can be combined with other flags:

```bash
sudo ./tuning/legacy/tune_r9700.sh --fan-curve "25 25 50 35 70 50 85 70 100 100" --tdp 180
```

Restore automatic (driver-controlled) fan speed:

```bash
sudo ./tuning/legacy/tune_r9700.sh --fan-auto
```

> **Note:** Fan settings are not persistent across reboots or driver reloads. Re-run the script after each boot to reapply. `--reset` also restores the fan curve to driver defaults.

## Fan control

The R9700 (Navi 48) does **not** use the standard `hwmon/pwm1_enable` interface. Fan control is via the newer `gpu_od/fan_ctrl/fan_curve` sysfs API, which accepts a 5-point hotspot-temperature-to-fan-speed mapping.

> **Commit required:** Writing the 5 curve points only stages them in the
> in-memory OD table — the SMU keeps using its previous curve until a commit
> (`c`) is written back to `fan_curve`. The new values *do* show up in a sysfs
> read-back even when uncommitted, which makes it look like the curve is active
> when it isn't. `amd_radeon_rdna_tuning.sh` writes that commit automatically
> after staging the points (and after `--fan-auto` / `--reset`). The same applies
> to the sibling nodes (`fan_minimum_pwm`, `fan_target_temperature`,
> `acoustic_target_rpm_threshold`, `fan_zero_rpm_enable`).

### Default fan curve (`tune_r9700.sh`)

| Point | Hotspot temp | Fan speed |
|-------|--------------|-----------|
| 0     | 25 °C        | 25%       |
| 1     | 50 °C        | 25%       |
| 2     | 70 °C        | 30%       |
| 3     | 85 °C        | 40%       |
| 4     | 100 °C       | 50%       |

The quieter `tune_r9700_quiet.sh` profile tops out at 35% (25/25/30/30/35) with a
210 W cap; `tune_r9700_max.sh` applies no fan curve and leaves the fan on the
driver's automatic control.

> **Hardware minimum:** The driver enforces a minimum of **25%** fan speed (`OD_RANGE: FAN_CURVE(fan speed): 25% 100%`). Any value below 25% is clamped automatically.

### `--fan-curve` format

```
"T0 P0 T1 P1 T2 P2 T3 P3 T4 P4"
```

- `Tn` — hotspot temperature in °C (must be strictly ascending, range 25–100)
- `Pn` — fan speed in % (range 25–100)

Example — aggressive curve for sustained compute:

```bash
sudo ./tuning/legacy/tune_r9700.sh --fan-curve "25 30 50 45 70 60 85 80 100 100"
```

### Other fan knobs

The curve alone is not a strict lookup table — the SMU blends it with several
acoustic targets. These are exposed as separate `gpu_od/fan_ctrl/*` nodes and
can be set independently (each is range-validated against the node's own
`OD_RANGE` and committed automatically):

| Flag                        | Node                            | Meaning |  |
| --------------------------- | ------------------------------- | --------------------------------------------------------------------- |  |
| `--fan-minimum-pwm PCT`     | `fan_minimum_pwm`               | Lowest fan duty the SMU may use (this card's floor is 25%). |  |
| `--fan-target-temp C`       | `fan_target_temperature`        | Temp the SMU holds; above it the fan ramps toward the acoustic limit. |  |
| `--acoustic-target-rpm RPM` | `acoustic_target_rpm_threshold` | RPM the SMU stays under until the target temp is exceeded. |  |
| `--acoustic-limit-rpm RPM`  | `acoustic_limit_rpm_threshold`  | Max RPM the SMU ramps to at/above the target temp. |  |
| `--fan-zero-rpm 0\          | 1`                              | `fan_zero_rpm_enable` | Allow the fan to fully stop when cool (not supported on every SKU). |

These combine with `--fan-curve` (or each other). Example — a curve that also
lets the fan idle-stop and holds a higher target temperature before ramping:

```bash
sudo ./tuning/legacy/tune_r9700.sh \
  --fan-curve "25 25 50 30 70 45 85 70 100 100" \
  --fan-target-temp 80 \
  --acoustic-target-rpm 1500 \
  --fan-zero-rpm 1
```

Inspect the current values of all of these with `--status`.

## Important

The voltage offset exposed by `amdgpu` is in `mV`, so the requested `-80mw` value is implemented as `-80 mV`.

You must enable overdrive support first.

Fedora/RHEL example:

```bash
sudo grubby --update-kernel=ALL --args="amdgpu.ppfeaturemask=0xffffffff"
```

Ubuntu/Debian GRUB example:

```bash
sudo sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="\(.*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 amdgpu.ppfeaturemask=0xffffffff"/' /etc/default/grub
sudo update-grub
```

Reboot after changing the kernel arguments.
