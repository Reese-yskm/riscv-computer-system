#!/usr/bin/env python3
"""Run native C/Python unit tests; no FPGA, serial port or RTL simulation."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cc", default=os.environ.get("HOST_CC", "gcc"),
                        help="Native GCC executable, not the RISC-V cross compiler")
    parser.add_argument("--only", choices=("all", "console", "editor", "am", "maze"), default="all",
                        help="Select host tests without building target firmware")
    args = parser.parse_args()
    software = Path(__file__).resolve().parents[2]
    platform = sorted((software / "am/platform/nexysa7").glob("*.c"))
    library = sorted((software / "am/klib").glob("*.c"))
    am_sources = ["am/tests/test_am_host.c", "sys.c", "key.c"]
    am_sources += [str(p.relative_to(software)) for p in platform + library]
    am_sources += ["am/assets/font_az.c", "am/apps/typing/game.c", "am/apps/dhrystone/dry.c"]
    targets = [
        ("console", ["tests/test_console_host.c", "sys.c", "shell.c", "eval.c"], []),
        ("editor", ["tests/test_editor_host.c", "sys.c", "shell.c", "eval.c", "editor.c", "input.c", "key.c"], []),
        ("am", am_sources, ["-Iam/include", '-DARCH_H="arch/riscv.h"', "-DAM_HOST_TEST"]),
        ("maze", ["am/tests/test_maze_host.c"], ["-Iam/include", '-DARCH_H="arch/riscv.h"',
                                                "-ffunction-sections", "-fdata-sections",
                                                "-Wl,--gc-sections"]),
    ]
    if args.only != "all":
        targets = [target for target in targets if target[0] == args.only]
    with tempfile.TemporaryDirectory(prefix="myos-am-tests-") as directory:
        for name, sources, extra in targets:
            executable = Path(directory) / (name + (".exe" if os.name == "nt" else ""))
            command = [args.cc, "-std=gnu11", "-O1", "-Wall", "-Wextra", "-Werror",
                       "-Wno-int-to-pointer-cast", "-I."]
            subprocess.run(command + extra + sources + ["-o", str(executable)],
                           cwd=software, check=True)
            subprocess.run([str(executable)], cwd=software, check=True, timeout=30)
    if args.only == "all":
        subprocess.run([sys.executable, "-m", "unittest", "-v", "test_uart_load"],
                       cwd=software, check=True)


if __name__ == "__main__":
    main()
