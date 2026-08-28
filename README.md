# Jolt vs Chez Scheme: hello-world startup benchmark

This project measures **whole-process runtime latency** and **peak resident set
size (RSS)** for equivalent hello-world programs in Jolt and Chez Scheme.
It covers source/interpreted invocation and optimized ahead-of-time (AOT) output.

The benchmark is intentionally tiny: it measures runtime/startup overhead, not
steady-state language throughput.

## Programs and modes

Both programs print exactly `Hello, world!` followed by a newline.

| Mode             | Command shape                                                    | Meaning                                                                       |
|------------------|------------------------------------------------------------------|-------------------------------------------------------------------------------|
| Jolt interpreted | `JOLT_AOT_CACHE=0 jolt run -m hello.core`                        | Jolt boots, reads/compiles the Clojure source at runtime, and invokes `-main` |
| Jolt AOT         | `jolt build ... --opt`, then executable                          | Optimized, closed-world, self-contained native executable                     |
| Chez interpreted | `scheme --script hello.ss`                                       | Chez boots and evaluates Scheme source                                        |
| Chez AOT         | `compile-program` at `optimize-level 3`, then `scheme --program` | Optimized native-code Chez fasl; the Chez launcher/runtime remains external   |

“Interpreted” is convenient shorthand for normal source execution. Jolt and
Chez both compile forms internally; it does **not** imply a byte-at-a-time tree
interpreter. Jolt's per-namespace AOT cache is explicitly disabled so this mode
cannot silently become a cache-hit benchmark. AOT compilation time is
deliberately excluded from runtime results.

The AOT artifacts are not equally packaged. Jolt's file embeds its runtime and
standard library and is directly executable. Chez's small `.so` fasl is loaded
by the external `scheme` executable and boot files. Artifact byte counts are
therefore reported as context but are not a like-for-like size comparison.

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

Without Nix, set `JOLT` and `CHEZ` if they are not on `PATH`:

```sh
JOLT=/path/to/jolt CHEZ=/path/to/scheme REPS=30 make bench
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

## Interpreting results

For hello world, lower time means faster process startup and lower RSS means a
smaller peak resident footprint. It does **not** establish application
throughput, GC performance, or performance after warm-up. In particular:

- Jolt source mode includes its compiler/runtime startup and project loading;
- Jolt AOT includes a much larger Clojure-compatible runtime than bare Chez;
- Chez AOT still launches Chez and loads its boot/runtime files;
- RSS accounting includes shared pages charged to the process and is OS-specific.

Use a computational benchmark with in-process timing for steady-state speed.

## Files

- `src/hello/core.clj` — Jolt program
- `hello.ss` — Chez program
- `compile-chez.ss` — optimized Chez AOT compilation
- `bench.sh` — build, validation, sampling, summarization, metadata
- `measure.py` — process timer and peak-RSS collector
- `flake.nix`, `flake.lock` — reproducible toolchain
