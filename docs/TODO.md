# TODO — open optimization ideas & next steps

The rig is back to **two R9700s** (a second card was bought in December 2026; see the
[root README](../README.md#project-status)). Items are ordered roughly by expected payoff.
Each notes whether it is **blocked** on something or **doable now**.

## 0. Radiance with both cards on CPU lanes — *next*

Move card `88:00.0` off the chipset, where it runs at PCIe 4.0 x4. There are two options:

- **The CPU-attached M.2_1 slot (PCIe 5.0 x4)** through an M.2-to-x16 riser. This is the
  planned option, and it keeps the RTX PRO 6000 in slot 1.
- **PCIe 5.0 x8/x8 in slots 1 and 2.** The RTX would then have to move.

Then re-test **Qwen3.8-Flash-Next and DeepSeek-V4.1-Flash on Radiance** against the baselines
in [radiance/README.md](../radiance/README.md#results-2026-12-05). Compare the result with the
[theoretical estimate](../radiance/README.md#theoretical-estimate-for-qwen38-flash-next-written-2026-12-06-before-the-move)
and fill in its "measured" row.

1. **Check the links.** Confirm the expected speed in `lspci -vv` → `LnkSta`:
   - x4 on the riser: 32 GT/s x4,
   - x8/x8: 32 GT/s x8.

   Also check that Radiance's startup report has no `link-below-max` warning, and that
   `dmesg | grep -i aer` stays quiet under load. Riser errors show up there; if they do,
   force the M.2 slot to Gen4.
2. **Turn p2p back on.** Remove `p2p: "off"` from both configs. Check that the first
   all-reduce completes, i.e. no hang and no exit code 70 after 60 s.
3. **Tune the all-reduce kernels.** Add the `all_reduce`, `ar_*` and `all_gather` ops to
   `radiance/tune.sh`. rad-tune measures them peer to peer.
4. **DeepSeek.** Comment out `expert-split: 272,112`: with equal links an even split
   should win. Keep batch 8192, then re-check 16384.
   - Current: 866 tok/s prefill at 32K, 27/33/32 decode.
   - Expected: ~900–1,100 prefill, decode +5–10 %.
5. **Flash-Next.**
   - Current: 2,749 tok/s prefill at 32K, 224/263/210 decode (memory at 1400 MHz).
   - Expected: decode +15–30 %, since the all-reduce stops going through host memory.
     Prefill gains moderately.
6. **Gate the measurement.** Run `benchmark/thermal-test.sh` on each card first, so a
   cooling problem cannot cap the result. Both cards hold −120 mV, 300 W and memory at
   1400 MHz today.

## 1. Re-baseline vLLM TP=2 on a healthy pair — *doable after 0*

The headline TP=2 prefill (~1841–1894 t/s) came from the previous pair. That pair was gated
by the second card's thermal-interface defect.

- **Cards.** The serviced card is fixed (verified August 2026: delta 37.4 °C, full 300 W,
  323 t/s; see
  [Post-RMA retest](r9700-mem-vendor-bios-variance.md#post-rma-retest--the-defect-is-gone-august-4-2026)).
  The new card measures healthy too (delta 37.8 °C, 294 W).
- **Expected.** About **1965 t/s prefill from the hardware alone** once both cards are on
  x8/x8. The x4 chipset slot would distort a TP=2 result.
- Background: [r9700-mem-vendor-bios-variance.md](r9700-mem-vendor-bios-variance.md#consequence-for-the-tp2-prefill-benchmarks).

## 1b. Re-test the repaired card periodically — *doable now*

If the cooler mount was marginal rather than properly redone, the defect can come back.
Re-run `benchmark/thermal-test.sh` after a few weeks of real load, and again before the
warranty expires.

- **What to watch.** The hotspot−edge delta: **~37 °C is healthy; drifting toward ~47 °C
  means the defect is returning.**
- **Evidence so far.** Two identically-run datasets are archived (June defective, August
  healthy). A third would make a strong warranty case.

## 2. Self-tune the missing FP8 block-GEMM configs — *doable now*

This is the one software lever from
[rdna4-fp8-findings.md](rdna4-fp8-findings.md#open-lever-not-done) that has not been
pulled. vLLM ships **zero** R9700 configs, so 5 Qwen3.6-27B shapes fall back to a default
kernel config:

- `(17408,5120)` gate_up
- `(5120,8704)` down
- `(8192,5120)` qkv
- `(7168,5120)` qkv-gated
- `(5120,3072)` o_proj

To do it:

1. Patch `get_weight_shapes`, which is hardcoded to DeepSeek-V3/R1, to the shapes above.
2. Run `benchmarks/kernels/benchmark_w8a8_block_fp8.py --tp-size 1`.

It is a multi-hour, CPU-bound Triton grind for a bounded but real gain on top of the
committed launch flags.

## 3. Track newer vLLM / AITER images — *doable now (monitor), verify later*

- `aml731/vllm-aiter:v0.21.0` **hangs on startup** (TP worker stalls on
  `allreduce_rms_fusion`). Re-test each newer tag for a fix.
- `VLLM_ROCM_USE_AITER_LINEAR=1` can't compile on gfx1201 (`module_quant` needs
  `vmem-to-lds-load-insts`). Re-test when the image's ROCm/LLVM toolchain updates. If it
  ever compiles, it is a potential fast path.

## 4. Find the memory-clock ceiling — *doable now (careful)*

1350 and 1400 MHz work on both cards (+3 % / +5 % decode; see
[r9700-oc-uv-findings.md](r9700-oc-uv-findings.md#memory-oc-works-after-all--the-cap-was-a-measuring-error-december-5-2026)).
1500 crashed a card and the machine.

- 1400 is validated. Sweep 1425 / 1450 / 1475 one card at a time.
- Read the real UCLK from `amd-smi metric -c`.
- Run each step separately, so a crash costs one result.

## 5. Re-validate boot-arg wins on the Z890 platform — *doable now*

`pcie_aspm.policy=performance` (+10.8 % dense decode) and `amdgpu.ras_enable=0` were
measured on the old B450/Ryzen rig. Confirm they still help on the Intel Z890 platform.

The current cmdline uses `pcie_aspm=off` instead of the policy setting.

## 6. Promote `--kv-cache-dtype fp8` to a documented toggle — *doable now (docs)*

It adds ~3 % prefill but costs ~20 % deep-context decode, so it is not a default. Wire it
as an opt-in flag in the compose/launch scripts for prefill-heavy workloads, rather than
leaving it only as a note.

## 7. Pre-benchmark health-check script — *doable now (code)*

A small wrapper that samples per-card junction, edge, power and clock during warm-up. It
should **refuse to benchmark (or warn loudly)** if the hotspot−edge delta or a shortfall
against the power ceiling signals a thermal defect. This would have caught card2's defect
before it silently capped the TP=2 numbers.

## 8. PP=2 vs TP=2 decision doc — *doable now (docs)*

The PP-vs-TP guidance is scattered across README notes. A short decision doc keyed on the
measured PCIe width of each slot (`lspci -vv … LnkSta`) would make the choice mechanical.

## 9. Broaden model coverage — *in progress*

The vLLM benchmarks cover Qwen3.6-27B and Gemma4. Radiance now adds two large MoE models
(Qwen3.8-Flash-Next and DeepSeek-V4.1-Flash). Dense-vs-MoE comparisons on vLLM are still
open.

## 10. Add a summary table to the raw benchmark log — *doable now (docs, low priority)*

`benchmark/R9700_benchmarks.md` is a long append-only log. A "best result per
model/backend" summary table at the top would make it navigable.

- Clear transcription typos in the command echoes were fixed.
- The `qwen35` vs `qwen36` model label in the captured `llama-bench` tables is left as-is.
  It may reflect genuinely different output between llama.cpp builds rather than a typo.
