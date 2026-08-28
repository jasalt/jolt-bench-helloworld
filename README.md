# Jolt vs Chez Scheme: hello-world startup benchmark

This project measures **whole-process runtime latency** and **peak resident set
size (RSS)** for equivalent hello-world programs in Jolt and Chez Scheme.
It covers source/interpreted invocation and optimized ahead-of-time (AOT) output.

The benchmark is intentionally tiny: it measures runtime/startup overhead, not
steady-state language throughput.

## Programs and modes

Both programs print exactly `Hello, world!` followed by a newline.

| Mode                | Command shape                                          | Meaning                                                                       |
|---------------------|--------------------------------------------------------|-------------------------------------------------------------------------------|
| Jolt interpreted    | `JOLT_AOT_CACHE=0 jolt run -m hello.core`              | Jolt boots, reads/compiles the Clojure source at runtime, and invokes `-main` |
| Jolt AOT            | `jolt build ... --opt --tree-shake`, then executable   | Optimized, tree-shaken, closed-world, self-contained native executable        |
| Chez interpreted    | `scheme --script hello.ss`                             | Full Chez boots with its optimizing compiler and evaluates Scheme source     |
| Chez AOT            | Compile at level 3, then `scheme --program`            | Full Chez loads the optimized native-code fasl                               |
| Petite interpreted  | `petite --script hello.ss`                             | Petite Chez evaluates source without loading the optimizing compiler         |
| Petite AOT          | Same fasl, then `petite --program`                     | Petite Chez loads the optimized fasl without the compiler                    |

“Interpreted” is convenient shorthand for normal source execution. Jolt and
Chez both compile forms internally; it does **not** imply a byte-at-a-time tree
interpreter. Jolt's per-namespace AOT cache is explicitly disabled so this mode
cannot silently become a cache-hit benchmark. AOT compilation time is
deliberately excluded from runtime results.

The AOT artifacts are not equally packaged. Jolt's file embeds its runtime and
standard library and is directly executable. Chez's small `.so` fasl is loaded
by either the external `scheme` or `petite` executable and boot files. Artifact
byte counts are context, not a like-for-like size comparison. Both Chez variants
run the exact same level-3 fasl, isolating the runtime cost of carrying the
optimizing compiler.

## Reproducible run with Nix

The flake pins nixpkgs and Jolt commit
`8fcba79f8b33628af926f88032d93a1b31c24235`. From this directory:

```sh
nix develop -c make bench
```

For a quicker or longer run:

```sh
REPS=10 nix develop -c make bench
REPS=100 nix develop -c make bench
```

The default is 30 measured fresh processes per mode, preceded by one unrecorded
warm-up process. Nix supplies Jolt, Chez Scheme, Python, awk, and the native
linker dependencies. `flake.lock` pins the non-local dependency revisions.
This makes the default Nix run independent of a neighboring checkout. To test a
local dirty checkout instead, use the non-Nix command below and record its commit
and status when publishing data.

Without Nix, set `JOLT`, `CHEZ`, and `PETITE` if they are not on `PATH`:

```sh
JOLT=/path/to/jolt CHEZ=/path/to/scheme PETITE=/path/to/petite \
  REPS=30 make bench
```

## Measurement method

`measure.py` starts every sample as a fresh child process, suppresses its output,
and uses:

- `time.perf_counter_ns()` for high-resolution elapsed wall time;
- `wait4(2)` resource usage for child user/system CPU and peak RSS;
- Linux `ru_maxrss` units (KiB), converted to MiB in the summary.

The pinned flake currently supports `x86_64-linux`, matching Jolt's supported
prebuilt Linux architecture and this collector's RSS-unit assumption.

Results are warm-cache startup measurements: the script validates each program
and performs one warm-up before collecting samples. It does not drop kernel
page caches. Run on an otherwise idle machine, keep power/thermal conditions
stable, and avoid comparing numbers collected on different hardware.

The script writes:

- `results/raw.tsv`: mode, repetition, wall/user/system seconds, peak RSS KiB;
- `results/summary.tsv`: median/min wall time and median/max peak RSS;
- `results/environment.tsv`: date, OS, CPU, runtime versions, repetitions, and
  AOT artifact sizes;
- `build/`: generated AOT artifacts and Jolt build intermediates.

`build/` and `results/` are ignored because measurements are machine-specific.
To preserve a published run, copy the result files into a dated, tracked folder
and document whether the machine was idle and how its CPU governor was set.

## Results from the current run

The checked `results/` snapshot was collected after applying the tuning below,
on 2026-08-28 with 30 fresh processes per mode on Linux 7.1.10, an AMD Ryzen 7
PRO 7840U, Jolt `8fcba79`, and Chez Scheme/Petite 10.4.1. The table reproduces
`results/summary.tsv`; Chez and Petite use identical source and AOT fasl:

| Mode                 | Median wall | Minimum wall | Median peak RSS | Maximum peak RSS |
|----------------------|------------:|-------------:|----------------:|-----------------:|
| Jolt interpreted     |  191.737 ms |   183.271 ms |      163.74 MiB |       163.99 MiB |
| Jolt optimized AOT   |   97.165 ms |    89.412 ms |       64.91 MiB |        65.06 MiB |
| Chez interpreted     |   55.403 ms |    50.893 ms |       47.39 MiB |        47.52 MiB |
| Chez optimized AOT   |   56.285 ms |    49.776 ms |       47.39 MiB |        47.52 MiB |
| Petite interpreted   |   36.617 ms |    33.248 ms |       31.27 MiB |        31.27 MiB |
| Petite optimized AOT |   38.691 ms |    33.336 ms |       31.14 MiB |        31.27 MiB |

### What these numbers show

- **Tree-shaken AOT roughly halves Jolt's startup cost.** Its median launch time
  falls by 94.572 ms (49.3%) and median peak RSS by 98.83 MiB (60.4%) relative
  to Jolt source execution. It avoids loading the compiler, compiling the app at
  launch, and retaining unreachable runtime code.
- **The full Chez compiler has a visible runtime cost.** Relative to Petite,
  full Chez adds 18.786 ms and 16.12 MiB in source mode, and 17.594 ms and
  16.25 MiB in AOT mode. Petite cuts median time by 31–34% and RSS by about 34%
  here. This is a launcher/deployment distinction: both execute the same Scheme
  source or the exact same compiled fasl.
- **Neither Chez variant demonstrates an AOT startup win for hello world.** Full
  Chez AOT is 0.882 ms slower than full Chez source; Petite AOT is 2.074 ms
  slower than Petite source. Their minima overlap closely and RSS is unchanged,
  so runtime boot dominates and these small median differences should not be
  treated as meaningful AOT regressions.
- **Jolt's relative gap depends on the Chez deployment.** Jolt source is 3.46×
  slower and 3.46× larger in RSS than full Chez, or 5.24× on both measures versus
  Petite. Jolt AOT is 1.73× slower and 1.37× larger than full Chez AOT, or 2.51×
  slower and 2.08× larger than Petite AOT. These are startup/runtime-footprint
  comparisons, not steady-state language throughput.

The generated Jolt executable is 9,307,304 bytes (8.88 MiB), while the Chez
fasl is 1,226 bytes. These values are deliberately not presented as a binary
size contest: the Jolt artifact is self-contained, but the Chez fasl relies on
the separately installed Chez executable, boot files, and runtime libraries.

## Platform tuning review

Two supported deployment choices reduce this startup workload substantially:

1. **Tree-shake Jolt AOT builds.** `--tree-shake` removes unreachable
   `clojure.core` and compiler/runtime code. A 30-process exploratory run on the
   same machine reduced Jolt AOT from 135.845 ms / 95.19 MiB to 92.503 ms /
   65.19 MiB: about 32% lower median time and 32% lower median RSS. It also
   reduced the executable observed during review from 11.98 MB to 9.31 MB. The
   benchmark now combines `--opt --tree-shake`; `--opt` alone optimizes executed
   code but does not minimize the runtime image.
2. **Deploy with `petite` when runtime compilation is unnecessary.** The full
   `scheme` executable includes the optimizing compiler, which neither this
   source hello world nor an already compiled fasl needs. An exploratory
   30-process run reduced source mode from 52.597 ms / 47.39 MiB to 38.379 ms /
   31.14 MiB and AOT from 54.885 ms / 47.39 MiB to 36.443 ms / 31.14 MiB. The
   benchmark retains both full Chez and Petite rows so the saving remains
   visible rather than silently selecting the faster launcher.

Other tested or available knobs are not useful defaults here:

- `JOLT_TRACE=0` made no repeatable startup/RSS improvement for this trivial
  program; tracing contributes almost no reachable application code.
- `JOLT_GC_TRIP_BYTES` values from 1 to 32 MiB produced no material reduction.
  Startup reconstructs the embedded heap and performs one collection; changing
  the allocation trip threshold is intended for allocation-heavy workloads, not
  hello world.
- Chez `optimize-level 3` is already used for the fasl. It cannot reduce the
  dominant launcher/runtime boot floor. Petite source mode is therefore a
  legitimate faster result than AOT within normal run-to-run variation.
- Jolt deliberately compiles generated Scheme at Chez optimize level 2 even for
  `--opt`: level 3 removes safety checks and would violate Jolt error semantics.
  It is not a valid benchmark tuning switch.
- Keeping a process alive, using a daemon/server, or timing repeated calls in one
  process would lower amortized latency dramatically on both platforms, but it
  changes this benchmark's fresh-process question rather than tuning it.

Use `JOLT_STARTUP_PROFILE=1 ./build/hello-jolt` to investigate future Jolt
changes. During review, almost all time was in Chez `Sbuild_heap`; `-main` itself
was below the profiler's millisecond resolution, confirming that reducing the
embedded reachable image is the effective lever.

## Interpreting results

For hello world, lower time means faster process startup and lower RSS means a
smaller peak resident footprint. It does **not** establish application
throughput, GC performance, or performance after warm-up. In particular:

- Jolt source mode includes its compiler/runtime startup and project loading;
- Jolt AOT includes a much larger Clojure-compatible runtime than bare Chez;
- Chez/Petite AOT still launches a host runtime and loads its boot files;
- RSS accounting includes shared pages charged to the process and is OS-specific.

Use a computational benchmark with in-process timing for steady-state speed.

## Files

- `src/hello/core.clj` — Jolt program
- `hello.ss` — Chez program
- `compile-chez.ss` — optimized Chez AOT compilation
- `bench.sh` — build, validation, sampling, summarization, metadata
- `measure.py` — process timer and peak-RSS collector
- `flake.nix`, `flake.lock` — reproducible toolchain
