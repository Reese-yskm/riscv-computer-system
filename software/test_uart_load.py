"""Host-only protocol tests; no FPGA, serial hardware or RTL simulator is used."""
import contextlib
import io
from pathlib import Path
import sys
import tempfile
import types
import unittest
from unittest.mock import patch

import uart_load


class BoardPort:
    def __init__(self, corrupt=False, reject=False):
        self.region = "i"
        self.index = 0
        self.memory = {"i": {}, "d": {}}
        self.pending = b""
        self.commands = []
        self.corrupt = corrupt
        self.reject = reject

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def reset_input_buffer(self):
        self.pending = b""

    def flush(self):
        pass

    def write(self, payload):
        command = payload.decode("ascii").strip()
        self.commands.append(command)
        answer = "K"
        if command == "r":
            self.region, self.index = "i", 0
        elif command in ("i", "d"):
            self.region, self.index = command, 0
        elif command == "q":
            answer = "R"
        elif command == "v":
            value = self.memory[self.region][self.index]
            if self.corrupt:
                value ^= 1
            answer = f"{value:08x}"
            self.index += 1
        elif command.startswith("@"):
            self.index = int(command[1:], 16)
        else:
            if self.reject:
                answer = "E"
            else:
                self.memory[self.region][self.index] = int(command, 16)
                self.index += 1
        self.pending = (answer + "\n").encode("ascii")
        return len(payload)

    def readline(self):
        result, self.pending = self.pending, b""
        return result


class LoaderTests(unittest.TestCase):
    def test_full_roundtrip_and_region_selection(self):
        port = BoardPort()
        loader = uart_load.Loader(port)
        loader.synchronize()
        loader.program_and_verify("i", [0x13, 0xFFFFFFFF, 0x80000000])
        loader.program_and_verify("d", [0, 0x12345678])
        loader.exchange("q", "R")
        self.assertEqual(port.memory["i"][2], 0x80000000)
        self.assertEqual(port.memory["d"][1], 0x12345678)
        self.assertEqual(port.commands[-1], "q")

    def run_main(self, port):
        serial = types.SimpleNamespace(
            Serial=lambda *args, **kwargs: port,
            EIGHTBITS=8, PARITY_ODD="O", STOPBITS_ONE=1)
        with patch.dict(sys.modules, {"serial": serial}), \
             patch.object(sys, "argv", ["uart_load.py", "COM_TEST"]), \
             patch.object(uart_load, "read_image", return_value=[0x13, 0x12345678]), \
             contextlib.redirect_stdout(io.StringIO()):
            uart_load.main()

    def test_run_only_after_both_images_verified(self):
        port = BoardPort()
        self.run_main(port)
        self.assertEqual(port.commands[-1], "q")
        self.assertEqual(port.commands.count("v"), 4)

    def test_readback_failure_never_runs(self):
        port = BoardPort(corrupt=True)
        with self.assertRaisesRegex(RuntimeError, "Readback mismatch"):
            self.run_main(port)
        self.assertNotIn("q", port.commands)

    def test_board_rejection_never_runs(self):
        port = BoardPort(reject=True)
        with self.assertRaisesRegex(RuntimeError, "Board rejected"):
            self.run_main(port)
        self.assertNotIn("q", port.commands)

    def test_timeout_and_short_write(self):
        port = BoardPort()
        port.readline = lambda: b"K"
        with self.assertRaisesRegex(RuntimeError, "incomplete reply"):
            uart_load.Loader(port).exchange("i", "K")
        port.write = lambda payload: len(payload) - 1
        with self.assertRaisesRegex(RuntimeError, "Incomplete serial write"):
            uart_load.Loader(port).exchange("i", "K")

    def test_image_validation(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "image.mem"
            path.write_text("00000013\nabcdef01\n", encoding="ascii")
            self.assertEqual(uart_load.read_image(path, 2), [0x13, 0xABCDEF01])
            with self.assertRaisesRegex(ValueError, "expected 3 words"):
                uart_load.read_image(path, 3)
            path.write_text("00000013\nzzzzzzzz\n", encoding="ascii")
            with self.assertRaisesRegex(ValueError, "8-hex-digit"):
                uart_load.read_image(path, 2)


if __name__ == "__main__":
    unittest.main()
