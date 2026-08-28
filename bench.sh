#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
jolt=${JOLT:-$(command -v jolt || true)}
chez=${CHEZ:-$(command -v scheme || true)}
petite=${PETITE:-$(command -v petite || true)}
reps=${REPS:-30}

[ -n "$jolt" ] && [ -x "$jolt" ] || {
  echo "error: Jolt not found; run with 'nix develop -c make bench'" >&2; exit 1;
}
[ -n "$chez" ] && [ -x "$chez" ] || {
  echo "error: Chez Scheme compiler not found; run with 'nix develop -c make bench'" >&2; exit 1;
}
[ -n "$petite" ] && [ -x "$petite" ] || {
  echo "error: Petite Chez runtime not found; run with 'nix develop -c make bench'" >&2; exit 1;
}

mkdir -p "$root/build" "$root/results"
rm -f "$root/results/raw.tsv" "$root/results/summary.tsv"

# AOT builds. --opt selects Jolt's optimization passes and --tree-shake drops
# unreachable runtime/compiler code. Chez's compile-program emits a native-code
# fasl at optimize-level 3; the full Scheme executable is needed only to compile.
(cd "$root" && "$chez" --script compile-chez.ss >/dev/null)
JOLT_PWD="$root" "$jolt" build -m hello.core -o "$root/build/hello-jolt" \
  --opt --tree-shake >/dev/null

check_output() {
  mode=$1; shift
  output=$("$@")
  [ "$output" = "Hello, world!" ] || {
    echo "$mode produced unexpected output: $output" >&2; exit 1;
  }
}

# "Interpreted" means source invocation through each implementation's normal
# runtime command. Jolt compiles/evaluates source at run time; Petite Chez
# evaluates source without loading the optimizing compiler. AOT measurements
# exclude compilation time.
check_output jolt-interpreted env JOLT_AOT_CACHE=0 JOLT_PWD="$root" "$jolt" run -m hello.core
check_output jolt-aot "$root/build/hello-jolt"
check_output chez-interpreted "$chez" --script "$root/hello.ss"
check_output chez-aot "$chez" --program "$root/build/hello-chez.so"
check_output petite-interpreted "$petite" --script "$root/hello.ss"
check_output petite-aot "$petite" --program "$root/build/hello-chez.so"

python=${PYTHON:-$(command -v python3)}
"$python" "$root/measure.py" jolt-interpreted "$reps" "$root/results/raw.tsv" \
  env JOLT_AOT_CACHE=0 JOLT_PWD="$root" "$jolt" run -m hello.core
"$python" "$root/measure.py" jolt-aot "$reps" "$root/results/raw.tsv" \
  "$root/build/hello-jolt"
"$python" "$root/measure.py" chez-interpreted "$reps" "$root/results/raw.tsv" \
  "$chez" --script "$root/hello.ss"
"$python" "$root/measure.py" chez-aot "$reps" "$root/results/raw.tsv" \
  "$chez" --program "$root/build/hello-chez.so"
"$python" "$root/measure.py" petite-interpreted "$reps" "$root/results/raw.tsv" \
  "$petite" --script "$root/hello.ss"
"$python" "$root/measure.py" petite-aot "$reps" "$root/results/raw.tsv" \
  "$petite" --program "$root/build/hello-chez.so"

awk -F '\t' '
function median(a,n, x,i,j,v) {
  for (i=1;i<=n;i++) x[i]=a[i]
  for (i=2;i<=n;i++) { v=x[i]; j=i-1; while(j>=1 && x[j]>v){x[j+1]=x[j];j--} x[j+1]=v }
  return n%2 ? x[(n+1)/2] : (x[n/2]+x[n/2+1])/2
}
{
  mode=$1; n[mode]++; wall[mode,n[mode]]=$3+0; rss[mode,n[mode]]=$6+0
  if (!(mode in minwall) || $3+0 < minwall[mode]) minwall[mode]=$3+0
  if (!(mode in maxrss) || $6+0 > maxrss[mode]) maxrss[mode]=$6+0
}
END {
  print "mode\tmedian_wall_ms\tmin_wall_ms\tmedian_peak_rss_MiB\tmax_peak_rss_MiB"
  order[1]="jolt-interpreted"; order[2]="jolt-aot"
  order[3]="chez-interpreted"; order[4]="chez-aot"
  order[5]="petite-interpreted"; order[6]="petite-aot"
  for (o=1;o<=6;o++) {
    m=order[o]; delete wa; delete ra
    for(i=1;i<=n[m];i++){wa[i]=wall[m,i];ra[i]=rss[m,i]}
    printf "%s\t%.3f\t%.3f\t%.2f\t%.2f\n",m,1000*median(wa,n[m]),1000*minwall[m],median(ra,n[m])/1024,maxrss[m]/1024
  }
}' "$root/results/raw.tsv" | tee "$root/results/summary.tsv"

{
  printf 'key\tvalue\n'
  printf 'date_utc\t%s\n' "$(date -u +%FT%TZ)"
  printf 'os\t%s\n' "$(uname -srm)"
  printf 'cpu\t%s\n' "$(awk -F: '/model name/{sub(/^ /,"",$2); print $2; exit}' /proc/cpuinfo 2>/dev/null || echo unknown)"
  printf 'jolt\t%s\n' "$($jolt --version 2>&1 | head -1)"
  printf 'chez_compiler\t%s\n' "$($chez --version 2>&1 | head -1)"
  printf 'chez_runtime\tpetite %s\n' "$($petite --version 2>&1 | head -1)"
  printf 'repetitions\t%s\n' "$reps"
  printf 'jolt_aot_bytes\t%s\n' "$(wc -c < "$root/build/hello-jolt")"
  printf 'chez_aot_fasl_bytes\t%s\n' "$(wc -c < "$root/build/hello-chez.so")"
} > "$root/results/environment.tsv"

printf '\nMetadata: %s\nRaw samples: %s\n' "$root/results/environment.tsv" "$root/results/raw.tsv"
