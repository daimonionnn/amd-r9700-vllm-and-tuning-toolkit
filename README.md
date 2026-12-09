# AMD Radeon AI PRO R9700 LLM Toolkit

Running and benchmarking local LLMs (vLLM, llama.cpp, Radiance) on AMD Radeon AI PRO R9700
cards, plus the tuning that makes them faster and the measurements behind it.

## Project status

**Active again, with two cards (2026-12).** A second Gigabyte Radeon AI PRO R9700 was bought
to replace the one that was sold, so the rig is back to a pair:

| Card | Memory / VBIOS | Slot | Tuning |
|:--|:--|:--|:--|
| `0000:05:00.0` (the serviced card) | Samsung / F40 | CPU, PCIe 5.0 x8 | −120 mV, memory 1400 MHz |
| `0000:88:00.0` (new, Dec 2026) | Samsung / F40 | chipset, PCIe 4.0 x4 | −120 mV, memory 1400 MHz |

Both cards share the box with an RTX PRO 6000. The first workload on the new pair is the
[Radiance](radiance/README.md) engine, serving Qwen3.8-Flash-Next and DeepSeek-V4.1-Flash
(vision) with tensor parallelism plus experts in system RAM.

The chipset x4 slot is temporary. Peer-to-peer does not work across it, and it is the
bottleneck whenever experts stream from RAM. The second card is due to move to CPU lanes
(PCIe 5.0 x4 through the M.2 slot, or x8/x8); that test is next in [docs/TODO.md](docs/TODO.md),
with a [speed estimate](radiance/README.md#next-both-cards-on-cpu-lanes) to check it against.

**History.**

- The previous pair was split in August 2026. The Samsung/F40 card went out on a warranty
  claim for a thermal-interface defect and spent nearly a month in service. Meanwhile the
  Hynix/F50 card was sold.
- The serviced card came back healthy. The claim was rejected as "fault not reproduced", yet
  the identical deep-prefill test shows the defect gone: hotspot−edge delta 47 → 37.4 °C,
  full 300 W budget, 323 t/s. Details:
  [Post-RMA retest](docs/r9700-mem-vendor-bios-variance.md#post-rma-retest--the-defect-is-gone-august-4-2026).

> **Reading the vLLM benchmark numbers?** The headline dual-GPU **TP=2 prefill
> (~1841–1894 t/s)** is from the previous pair and is a *lower bound*. It was measured
> while the second card was still throttling and gating the pair. A healthy pair should reach ~1965 t/s from the hardware
> alone; details in
> [docs/r9700-mem-vendor-bios-variance.md](docs/r9700-mem-vendor-bios-variance.md#consequence-for-the-tp2-prefill-benchmarks).

## Layout

This workspace includes scripts organised into these folders:

- **`tuning/`** — tuning helpers and findings: `lact_voltage_offset.py` (set a card's undervolt through the LACT daemon, no sudo); the older sysfs scripts live in [`tuning/legacy/`](tuning/legacy/README.md)
- **`radiance/`** — Radiance engine configs and start/stop scripts for both cards. See [radiance/README.md](radiance/README.md).
- **`ui/`** — a small web chat client that shows prefill/decode speed per reply. See [ui/README.md](ui/README.md).
- **`llm/`** — ROCm install + llama.cpp source / compiled runtimes (and the heavy vLLM build artefacts: `vllm-venv/`, `vllm-src/`, `flash-attention/`)
- **`vllm/`** — vLLM tooling (now split into `vllm/baremetal/` and `vllm/docker/`). See [vllm/README.md](vllm/README.md).
- **`benchmark/`** — llama.cpp Vulkan + ROCm benchmarking scripts and results
- **`docs/`** — written-up findings, field notes and investigations. Start at [docs/README.md](docs/README.md).

## Tuning

Set the cards' overdrive values with **[LACT](https://github.com/ilya-zlobintsev/LACT)**. It
configures each card separately, stores the settings in `/etc/lact/config.yaml` and
re-applies them at boot. What this repo adds is *which* values are worth setting for LLM
inference and how to verify them.

**Current settings (both cards):** power cap 300 W, voltage offset −120 mV, memory clock
1400 MHz, performance level `auto`.

- **Memory OC works.** 1350 MHz gives +3 % decode and 1400 MHz +5 % (prefill unchanged).
  Measure the real clock with `amd-smi metric -c`, not `rocm-smi`, which cannot show
  overdriven clocks. 1500 MHz crashed a card, so go up in small steps.
- **The undervolt helps on a power-limited card.** −120 mV gives +6–9 % prefill on both
  current cards. Limits differ between two cards of the same model, so sweep each card.
- **Forced performance levels made things slower.** Leave the governor on `auto`.
- Details: [docs/r9700-oc-uv-findings.md](docs/r9700-oc-uv-findings.md).

**Host requirements** (kernel command line, then reboot):

- `amdgpu.ppfeaturemask=0xffffffff` unlocks overdrive; LACT needs it too.
- `amdgpu.runpm=0` stops runtime PM. After a card suspends and resumes, its SMU refuses
  every undervolt change ("Failed to upload overdrive table").

Ubuntu/Debian GRUB example:

```bash
sudo sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="\(.*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 amdgpu.ppfeaturemask=0xffffffff amdgpu.runpm=0"/' /etc/default/grub
sudo update-grub
```

**Tools here:**

- [`tuning/lact_voltage_offset.py`](tuning/lact_voltage_offset.py) `<bus> <mV>` sets one
  card's offset through the LACT daemon socket, so a sweep can be scripted with a
  benchmark after each step.
- [`benchmark/thermal-test.sh`](benchmark/thermal-test.sh) runs a sustained 10-minute
  prefill and logs hotspot, edge, power and clocks. Use it to validate a setting and to
  catch a cooling defect (a hotspot−edge delta drifting from ~37 °C toward ~47 °C).
- [`tuning/legacy/`](tuning/legacy/README.md) holds the older sysfs scripts
  (`tune_r9700*.sh`, fan curves, `force_pcie_link.sh`) for machines without LACT.

## Multi-GPU support (1..N RDNA cards)

> **Running two R9700s on a B450 / Cezanne ITX system?** Read
> [docs/dual-gpu-bifurcation-notes.md](docs/dual-gpu-bifurcation-notes.md)
> first — there are real PCIe bifurcation quirks (broken `x8/x8` mode,
> Gen1-x4 link training on the secondary slot) documented there.

Every script in `tuning/legacy/`, `llm/`, `vllm/` and `benchmark/` accepts a unified `--gpus`
selector for choosing which RDNA GPUs to act on. The selector understands
several forms — pick whichever is most convenient:

| Form                               | Meaning                                           |
|------------------------------------|---------------------------------------------------|
| `--gpus all` *(default)*           | Every detected discrete RDNA GPU                  |
| `--gpus 1`                         | First RDNA GPU only (PCI-BDF order)               |
| `--gpus 2`                         | First N RDNA GPUs                                 |
| `--gpus 0,2`                       | Specific RDNA indices (zero-based, iGPU excluded) |
| `--gpus 0000:03:00.0,0000:0f:00.0` | Explicit PCI BDFs (most robust)                   |

Environment-variable fallback: `export RDNA_GPUS=...` is used when `--gpus`
is not passed (handy for systemd units such as `tuning/legacy/r9700-tune.service`).

The shared helper `lib/rdna_detect.sh` detects discrete RDNA cards by:

1. Filtering PCI vendor `0x1002` devices driven by the `amdgpu` kernel module.
2. Requiring at least 4 GiB of dedicated VRAM (excludes integrated GPUs like
   Cezanne/Renoir, which only carve out a small system-RAM region).
3. Sorting deterministically by PCI BDF, so "RDNA index 0" means the same
   thing across the tuning, ROCm and Vulkan scripts.

For the benchmarks (`benchmark/run_llm_benchmark_*.sh`), selecting more than
one GPU runs **per-GPU passes followed by a combined multi-GPU pass** so you
can compare scaling. Use `--no-per-gpu-sweep` to skip the individual passes.

Examples:

```bash
# Run ROCm inference using both R9700s (layer-split by llama.cpp)
./llm/run_inference_rocm.sh --gpus all ~/models/some-model.gguf

# Benchmark just the first card, ROCm
./benchmark/run_llm_benchmark_rocm.sh --gpus 0

# Serve Qwen3-30B-A3B-Instruct FP8 with vLLM, tensor-parallel across all detected R9700s
./vllm/baremetal/install_vllm_rocm.sh            # first-time setup (RDNA4 stack: AITER + custom RCCL + patches)
./vllm/baremetal/run_vllm_server.sh              # uses all RDNA GPUs, TP=N auto

# Benchmark vLLM (single-shot or full sweep)
./vllm/baremetal/bench-vllm.sh --num-prompts 4 --input-len 256 --output-len 32   # smoke test
./vllm/baremetal/bench-vllm-suite.sh             # per-GPU + combined TP=N passes
```

## ROCm Compatibility

For ROCm installation on this GPU across Ubuntu versions, see the [benchmark README](benchmark/README.md#rocm-ubuntu-compatibility--workarounds).

ROCm and llama.cpp runtimes live in `llm/` — see [llm/install_rocm7_and_compile_llama.sh](llm/install_rocm7_and_compile_llama.sh).

## vLLM on R9700 / gfx1201

The vLLM documentation has moved into [vllm/README.md](vllm/README.md).

Quick links:
- Baremetal workflow: [vllm/baremetal](vllm/baremetal)
- Docker workflow: [vllm/docker](vllm/docker)
- Full guide: [vllm/README.md](vllm/README.md)

## Tested Environment

Validated on two systems (the dual-GPU tooling and benchmarks have been run on both):

**Current rig — Intel (December 2026):**
- **CPU**: Intel Core Ultra 7 270K Plus
- **Mainboard**: ASUS ProArt Z890-Creator WiFi
- **GPU**: 2× AMD Radeon AI PRO R9700 (Navi 48): one on CPU PCIe 5.0 x8, one on the
  chipset's PCIe 4.0 x4 (a move to CPU lanes is planned); plus an NVIDIA RTX PRO 6000 Blackwell
- **RAM**: 256 GB DDR5 (4 × 64 GB) at **6000 MT/s**. XMP 6400 corrupted data under
  sustained load with two DIMMs per channel.
- **OS / kernel**: Ubuntu 26.04.1 LTS, Linux 7.0.0-44-generic x86_64
- **Kernel args**: `iommu=pt amdgpu.ppfeaturemask=0xffffffff amdgpu.ras_enable=0 amdgpu.runpm=0 pcie_aspm=off`

The June 2026 vLLM results on this board used a Core Ultra 5 250K Plus with 96 GB
DDR5-6000 CL30, kernel 6.17.0-35, and the previous pair (both cards at PCIe 5.0).

**Original rig — AMD (bifurcated PCIe, see [docs/dual-gpu-bifurcation-notes.md](docs/dual-gpu-bifurcation-notes.md)):**
- **CPU**: AMD Ryzen 7 5700G
- **GPU**: 1–2× AMD Radeon AI PRO R9700 (Navi 48)
- **RAM**: 64 GB
- **OS**: Ubuntu 25.10
- **Kernel**: Linux 6.17.0-23-generic x86_64

> The migration from the bifurcated AMD rig to the full-PCIe-5.0 Intel rig made
> vLLM **TP=2** viable again (~3–5.5× prefill recovery) — see
> [benchmark/R9700_benchmarks.md](benchmark/R9700_benchmarks.md#vllm-tp2--intel-z890-platform-migration-june-17-2026).

## A note on risk

Overdrive tuning — through LACT or the legacy scripts — writes `amdgpu` voltage offsets,
clock limits, power caps and fan curves. That is the point, but it means it can make a GPU
unstable, and undervolting in particular fails in ways that are easy to miss: a card can
pass a short benchmark and then fault under sustained load
([an example, with the kernel trace](docs/r9700-oc-uv-findings.md#stability-limit-150-mv--330-w-crashes)).
Values that work on the cards here may not work on yours — silicon, VBIOS and cooling all
vary, even between two cards of the same model
([measured](docs/r9700-mem-vendor-bios-variance.md)). Validate any setting under a long,
hot run before relying on it, and check whether tuning affects your warranty.

## License

[MIT](LICENSE) — © 2026 Daimonion. Use it however you like; please keep the copyright
notice. Community findings referenced in `docs/` belong to their original authors and are
credited inline.
