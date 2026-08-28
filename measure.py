#!/usr/bin/env python3
"""Measure fresh child processes with a high-resolution clock and wait4 RSS."""

import os
import sys
import time


def measure(argv: list[str], env: dict[str, str]) -> tuple[float, float, float, int]:
    # Start before fork so an exceptionally fast child cannot finish before the
    # parent records the timestamp.
    started = time.perf_counter_ns()
    pid = os.fork()
    if pid == 0:
        try:
            devnull = os.open(os.devnull, os.O_WRONLY)
            os.dup2(devnull, 1)
            os.dup2(devnull, 2)
            os.execvpe(argv[0], argv, env)
        except BaseException as exc:
            print(f"exec failed: {exc}", file=sys.stderr)
            os._exit(127)

    _, status, usage = os.wait4(pid, 0)
    elapsed = (time.perf_counter_ns() - started) / 1_000_000_000
    if status != 0:
        raise SystemExit(f"command exited with wait status {status}: {argv!r}")
    return elapsed, usage.ru_utime, usage.ru_stime, usage.ru_maxrss


def main() -> None:
    if len(sys.argv) < 5:
        raise SystemExit("usage: measure.py MODE REPS OUT COMMAND [ARG ...]")
    mode, reps_text, output, *argv = sys.argv[1:]
    reps = int(reps_text)
    env = os.environ.copy()

    # One unrecorded process warms filesystem pages and runtime caches.
    measure(argv, env)
    with open(output, "a", encoding="utf-8") as stream:
        for index in range(1, reps + 1):
            wall, user, system, rss = measure(argv, env)
            stream.write(
                f"{mode}\t{index}\t{wall:.9f}\t{user:.9f}\t{system:.9f}\t{rss}\n"
            )


if __name__ == "__main__":
    main()
