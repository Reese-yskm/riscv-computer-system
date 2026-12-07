#!/usr/bin/env python3
"""Load full IMEM/DMEM images, read every word back, then restart the CPU.

Requires pyserial only when opening a real port. SW14 must enter loader mode.
No q/run is sent on error; the CPU remains held in reset by the loader.
"""
import argparse
from pathlib import Path
import re
import sys
import time


def read_image(path, depth):
    tokens = Path(path).read_text(encoding="ascii").split()
    if len(tokens) != depth:
        raise ValueError(f"{path}: expected {depth} words, got {len(tokens)}")
    if any(re.fullmatch(r"[0-9a-fA-F]{8}", word) is None for word in tokens):
        raise ValueError(f"{path}: expected plain 8-hex-digit words")
    return [int(word, 16) for word in tokens]


class Loader:
    def __init__(self, port):
        self.port = port

    def exchange(self, line, expected=None):
        payload = line.encode("ascii") + b"\n"
        if self.port.write(payload) != len(payload):
            raise RuntimeError("Incomplete serial write")
        self.port.flush()
        reply = self.port.readline()
        if not reply.endswith(b"\n"):
            raise RuntimeError(f"Timeout or incomplete reply to {line!r}: {reply!r}")
        text = reply.strip().decode("ascii", errors="strict")
        if text == "E":
            raise RuntimeError(f"Board rejected {line!r}; restart from r and reload")
        if expected is not None and text != expected:
            raise RuntimeError(f"Expected {expected!r}, got {text!r}")
        return text

    def synchronize(self):
        # Ignore an old application banner/loader greeting, then reset protocol.
        for _ in range(3):
            self.port.reset_input_buffer()
            self.port.write(b"r\n")
            self.port.flush()
            deadline = time.monotonic() + 3.0
            while time.monotonic() < deadline:
                response = self.port.readline()
                if response.strip() == b"K":
                    return
        raise RuntimeError("Loader not ready: set SW14=0 then 1; use 115200 8O1")

    def program_and_verify(self, selector, words, progress=None):
        self.exchange(selector, "K")
        for index, word in enumerate(words):
            self.exchange(f"{word:08x}", "K")
            if progress and (index % 512 == 0 or index + 1 == len(words)):
                progress("write", index + 1, len(words))

        self.exchange(selector, "K")  # Select region and reset word index.
        for index, word in enumerate(words):
            actual = self.exchange("v")
            if re.fullmatch(r"[0-9a-fA-F]{8}", actual) is None:
                raise RuntimeError(f"Invalid readback at word {index}: {actual!r}")
            if int(actual, 16) != word:
                raise RuntimeError(
                    f"Readback mismatch at word {index}: {actual} != {word:08x}")
            if progress and (index % 512 == 0 or index + 1 == len(words)):
                progress("verify", index + 1, len(words))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", help="Windows COM port or Linux serial device")
    parser.add_argument("--imem", type=Path, default=Path(__file__).parent/"build/instruction.mem")
    parser.add_argument("--dmem", type=Path, default=Path(__file__).parent/"build/data.mem")
    args = parser.parse_args()
    # Validate files before touching the board or opening a serial port.
    imem = read_image(args.imem, 16384)
    dmem = read_image(args.dmem, 32768)
    try:
        import serial
    except ImportError:
        parser.error("Install pyserial: python -m pip install pyserial")

    print("Set SW14=0 then 1; close other applications using this port.")
    print("Full write and word-by-word readback can take several minutes.")
    with serial.Serial(args.port, baudrate=115200, bytesize=serial.EIGHTBITS,
                       parity=serial.PARITY_ODD, stopbits=serial.STOPBITS_ONE,
                       timeout=2, write_timeout=2, xonxoff=False,
                       rtscts=False, dsrdtr=False) as port:
        loader = Loader(port)
        loader.synchronize()
        for name, selector, words in [("IMEM", "i", imem), ("DMEM", "d", dmem)]:
            print(f"\n{name}:")
            loader.program_and_verify(
                selector, words,
                lambda phase, done, total: print(f"\r{phase}: {done}/{total}",
                                                end="", flush=True))
            print()
        loader.exchange("q", "R")
        print("Both images verified. CPU restarting at PC=0. Set SW14 back to 0.")


if __name__ == "__main__":
    try:
        main()
    except (Exception, KeyboardInterrupt) as error:
        print(f"\nLoad stopped: {error}\nNo run command is sent after a failed transfer.",
              file=sys.stderr)
        sys.exit(1)
