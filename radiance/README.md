# Radiance on 2× R9700

[Radiance](https://hub.docker.com/r/stilldeadcode/radiance) serves `.rad` containers. Here it runs
large MoE models with tensor parallelism across both R9700s, using system RAM for whatever does
not fit in 2 × 32 GB of VRAM. Tested in December 2026 with image `stilldeadcode/radiance:2.5.0`.

| Model | Container | Config |
|:--|:--|:--|
| Qwen3.8-Flash-Next | `StillDeadcode/qwen3.8-next-flash-iqr-v4` (113 GiB) | [flashnext.radiance.yaml](flashnext.radiance.yaml) |
| Qwen3.8-Flash-Next, abliterated (refusals removed) | `StillDeadcode/qwen3.8-next-flash-uncensored-iqr-v4` (113 GiB) | [flashnext-unc.radiance.yaml](flashnext-unc.radiance.yaml) |
| DeepSeek-V4.1-Flash-1017, with vision | `bakon3/DeepSeek-V4.1-Flash-1017-IQ2XXS-vision-uncensored-rad` (259 GiB) | [ds41.radiance.yaml](ds41.radiance.yaml) |

## Usage

```bash
radiance/start-qwen.sh             # Qwen3.8-Flash-Next on :8000
radiance/start-qwen-uncensored.sh  # the same model, abliterated
radiance/start-deepseek.sh         # DeepSeek-V4.1-Flash (vision) on :8000
radiance/stop.sh
radiance/run.sh flashnext|flashnext-unc|ds41|stop    # the same, with a parameter
docker logs -f radiance-r9700          # startup takes ~40 s (DeepSeek)
```

- **One model at a time.** Starting the other one replaces the running server.
- **API.** OpenAI-compatible at `http://127.0.0.1:8000/v1`. Every config also answers to
  the model name `radiance`, so a client does not need to change when the model does.
- **Key.** Requests need `Authorization: Bearer <key>`. `run.sh` generates the key on
  first use in `~/.config/radiance/api-key`.
- **Engine dashboard.** `http://127.0.0.1:8000/` asks for the key in the browser. It shows
  VRAM, the queue, draft acceptance and link counters. `/metrics` serves Prometheus and
  `/diagnostics` serves JSON findings.
- **Chat UI.** Use [`../ui/`](../ui/README.md) for chatting with per-reply prefill and
  decode numbers.
- **Models** live in `~/models/rad/<name>/` (override with `RADIANCE_MODELS`).
- **DeepSeek extra files.** DeepSeek also needs `chat_template.jinja` and
  `expert-stats.json` from its repo, next to the `.rad`.

### Kernel tuning

[`tune.sh`](tune.sh) `flashnext|ds41` runs `rad-tune` with the server stopped. It writes the
tune cache to `~/models/rad/radiance-home/tune/`, and `run.sh` loads it at startup.

Only the compute kernels are tuned. The all-reduce and all-gather kernels are tuned peer to
peer, which hangs on the current slot layout (see below). For Flash-Next the cache measured the
same as no cache.

## Host requirements

- **`iommu=pt`** on the kernel command line. Without it the IOMMU blocks the cards' peer writes
  (`DMAR: [DMA Write NO_PASID] ... fault reason 0x71`).
- **`amdgpu.runpm=0`.** Otherwise a card can runtime-suspend, and after the resume its SMU
  refuses every undervolt change. See
  [r9700-oc-uv-findings.md](../docs/r9700-oc-uv-findings.md#runtime-pm-breaks-the-undervolt-failed-to-upload-overdrive-table-august-4-2026).
- **No `amdgpu.pcie_gen_cap`.** A leftover `amdgpu.pcie_gen_cap=3` held both cards at Gen1,
  and Flash-Next prefill fell from ~2,700 to 360 tok/s.
- **RAM that is actually stable.** The 4 × 64 GB DDR5 kit (2 DIMMs per channel) passes
  everyday use at XMP 6400 but silently flips bits under sustained load.
  - Both multi-hundred-GB downloads failed sha256 at 6400, 6333 and 6267 MT/s (at 1.43 V).
  - At 6000 MT/s with auto voltage they verified first time.
  - DeepSeek keeps ~90 GiB of experts in pinned RAM, so a flipped bit there is a wrong answer.

## Current slot layout and its limits

| Card | Slot | Link | Radiance rank |
|:--|:--|:--|:--|
| `0000:05:00.0` | CPU | PCIe 5.0 x8 | 0 |
| `0000:88:00.0` | chipset | PCIe 4.0 x4 | 1 |

(The RTX PRO 6000 at `01:00.0` takes the other CPU lanes.)

- **Peer to peer does not work across this pair.** Writes from a card on a CPU root port to
  one behind the chipset never land, and the first all-reduce hangs: Radiance exits with
  code 70 after 60 s, and there is no DMAR or AER error.
  - Both configs therefore set `p2p: "off"`, and the ranks exchange data through pinned
    host memory.
  - Retesting at full link speed hung the same way.
- **The x4 link is the bottleneck** whenever experts stream from RAM.

## Results (2026-12-05)

Both cards are undervolted to −120 mV (300 W cap, `auto` governor) and RAM runs at 6000 MT/s.
The tables below are with GPU memory at stock clock; memory OC to 1350/1400 MHz came last
(see the note under Flash-Next).

- **Prefill** is cold, single request, a 4K/32K/128K-token prompt.
- **Decode** is the mean of 2 × 512 tokens for each of three prompts (English prose, code, Slovak).

### Qwen3.8-Flash-Next

| | Prefill 4K | 32K | 128K | Decode prose / code / Slovak |
|:--|--:|--:|--:|--:|
| **current config** | **2,853** | **2,749** | ~2,670 | **215 / 249 / 194** |
| same, cards held at Gen1 (`pcie_gen_cap`) | 360 | — | — | 127 / 137 / 118 |

- **Default batch size.** `max-num-batched-tokens` 2048 (the model card's value) is the best
  setting: 4096 lost 13 % prefill and 1024 lost 37 %.
- **Draft depth.** 3 speculative tokens is as good as 4; 2 is worse.
- **`expert-split` is ignored.** This architecture plugin shards every expert across the ranks
  (tensor parallel) instead of giving each rank whole experts.
- **Run-to-run variation.** Decode varies about ±10 % between runs (draft acceptance).
- **GPU memory overclocked.** Decode is 223 / 259 / 206 at 1350 MHz and 224 / 263 / 210 at 1400 MHz.
  Prefill is unchanged (2853 / 2742 / 2675 at 4K / 32K / 128K).
- **Vision works.**

### DeepSeek-V4.1-Flash IQ2_XXS (vision)

| Config | Prefill 4K | 32K | 128K | Decode prose / code / Slovak |
|:--|--:|--:|--:|--:|
| even split, batch 4096 | 257 | 271 | 286 (7:04 min) | 21 / 22 / 25 |
| `expert-split 260,124` | 526 | 556 | — | 27 / 31 / 32 |
| `expert-split 272,112` | 560 | 595 | — | 27 / 30 / 32 |
| `expert-split 288,96` | 545 | 574 | — | 26 / 27 / 31 |
| **272,112 + batch 8192 (current)** | **730** | **866** | **820 (2:28 min)** | **27 / 33 / 32** |
| 272,112 + batch 16384 | 659 | 895 | 866 | 26 / 30 / 31 |

- **Where the experts live.** About 90 GiB of the routed experts live in the pinned host pool.
  - **Decode** computes them on the CPU, so it is bound by RAM and the CPU.
  - **Prefill** streams every rank's pooled experts over its link once per chunk.
- **Even split.** With an even split, each rank streams ~45 GiB per chunk. The x4 card needs
  several times longer for that than the x8 card, so it gates both.
- **`expert-split`.** This plugin gives each rank whole experts, so `expert-split` can move
  them toward the fast link: 272 for the x8 card and 112 for the x4 card. That leaves ~73 GiB
  vs ~15 GiB in each rank's pool and doubled prefill.
- **Batch size.** A 8192-token batch spreads each pass over twice the tokens (+45 %).
  - The cost: the KV cache then holds ~1.9 full 131K sessions instead of 4. One session still
    gets the full 131,072 tokens.
  - 16384 is not worth it: short prompts get slower, and ~40 GiB of experts no longer fit the
    pinned pool.
- **Decode improvement.** Part of the decode gain over the first row may come from switching
  the CPU from `balanced` to `performance`. That switch happened between the runs.
- **Vision.** A 512 px image (195 prompt tokens) is answered in ~4 s, correctly (shapes and
  colours, digits).
- **Comparison.** The same model class runs at 122–134 tok/s decode and ~3,800 tok/s prefill
  on a single RTX PRO 6000 with Basalt (UD-IQ2_XXS, nearly all of it in VRAM).

Logs: the `logs/` of the benchmark scripts. Telemetry for the new card's undervolt run:
[`../benchmark/results/thermal_20261205_184906.csv`](../benchmark/results/thermal_20261205_184906.csv).

## Next: both cards on CPU lanes

Moving card `88:00.0` off the chipset should let p2p work (both cards behind CPU root ports)
and widen the slow link. Two layouts are planned:

- **Gen5 x8 + Gen5 x4.** Card 88 goes to the CPU-attached M.2_1 slot (PCIe 5.0 x4) through an
  M.2-to-x16 riser. The RTX PRO 6000 keeps slot 1 at x8.
- **Gen5 x8 / x8.** Both Radeons use slots 1 and 2. This board only offers x8/x8 there, so the
  RTX PRO 6000 would have to move to M.2 or the chipset slot.

The test plan is in [docs/TODO.md](../docs/TODO.md#0-radiance-with-both-cards-on-cpu-lanes--next).

### Theoretical estimate for Qwen3.8-Flash-Next (written 2026-12-06, before the move)

These numbers are not measurements. Both cards are at −120 mV with memory at 1400 MHz, and the
values are in tok/s. Measured results go into the "measured" row once the cards are moved.

| Layout | Slow link | Prefill 4K | 32K | 128K | Decode prose / code / Slovak |
|:--|--:|--:|--:|--:|--:|
| **today:** x8 + chipset Gen4 x4, p2p off (measured) | ~7 GB/s | 2,853 | 2,742 | 2,675 | 224 / 263 / 210 |
| x8 + CPU Gen5 x4, p2p on | ~14 GB/s | ~3,700–4,550 | ~3,550–4,400 | ~3,500–4,300 | ~260–290 / 300–340 / 240–275 |
| x8 + CPU Gen4 x4 (riser fallback), p2p on | ~7 GB/s | ~2,750–3,000 | ≈ today | ≈ today | ~260–290 / 300–340 / 240–275 |
| x8 / x8 Gen5, p2p on | ~28 GB/s | ~4,500–6,000 | ~4,400–5,800 | ~4,200–5,500 | ~270–300 / 315–355 / 250–285 |
| *measured after the move* | | | | | |

How the estimate was made:

- **Prefill follows the slower card's link.** Moving from Gen1 to today's links raised card 88's
  bandwidth ~7× and raised prefill 7.6× (360 → 2,750 tok/s). Experts held in RAM (~76 GiB)
  stream over PCIe, and the faster card waits for the slower one.
  - Doubling the slow link gives up to 2×. The estimate assumes +30–60 %, because compute and
    the x8 card start to limit before that.
  - At x8/x8 a pure link limit would allow ~11,000 tok/s, so the cards' compute becomes the
    ceiling. The estimate puts that ceiling at roughly 5,000–6,000 tok/s.
- **Decode follows p2p.** With `p2p: "off"` every all-reduce goes through host memory. These
  are small messages, so latency counts, not bandwidth.
  - Working p2p is worth an estimated +15–30 %.
  - Link width adds little on top: Gen4 vs Gen5 x4 is about 0 %, and x8 vs x4 about +3–5 %.
- **Risks.**
  - A 30–50 cm riser may not hold Gen5 and may need the M.2 slot forced to Gen4.
  - p2p between the M.2 root port and a CPU slot is unverified.
  - Decode varies about ±10 % run to run (draft acceptance), so measure it more than once.

DeepSeek should gain more prefill, because the even expert split becomes possible again. Earlier
estimate at x8/x8: ~900–1,100 tok/s prefill, decode +5–10 % (still CPU/RAM-bound).
