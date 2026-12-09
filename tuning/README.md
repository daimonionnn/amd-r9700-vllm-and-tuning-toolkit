# Tuning

Set overdrive values with [LACT](https://github.com/ilya-zlobintsev/LACT); the recommended values,
host requirements and how to validate them are in the
[root README](../README.md#tuning) and [docs/r9700-oc-uv-findings.md](../docs/r9700-oc-uv-findings.md).

- [`lact_voltage_offset.py`](lact_voltage_offset.py) `<bus> <mV>` — set one card's voltage offset
  through the LACT daemon socket (`/run/lactd.sock`, no sudo for members of its group) and print the
  resulting `OD_VDDGFX_OFFSET`. Useful for scripted undervolt sweeps with a benchmark after each step.
- [`legacy/`](legacy/README.md) — the older scripts that write `amdgpu` sysfs directly
  (`tune_r9700*.sh` presets, fan curves, `r9700-tune.service`, and `force_pcie_link.sh` for the old
  B450 board). For machines without LACT.
