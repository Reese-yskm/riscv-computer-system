"""Host-only binary protocol tests. No physical serial port or RTL simulation."""
import contextlib
import io
from pathlib import Path
import struct
import sys
import tempfile
import types
import unittest
from unittest.mock import patch
import uart_load

class BoardPort:
    def __init__(self, reply=b"K\n", short=False):
        self.memory={"i":{},"d":{}}
        self.commands=[]
        self.pending=b""
        self.block_reply=reply
        self.short=short
        self.blocks=[]
    def __enter__(self): return self
    def __exit__(self,*args): return False
    def flush(self): pass
    def reset_input_buffer(self): self.pending=b""
    def write(self,payload):
        if payload.startswith(b"b\n"):
            region,index,count=struct.unpack("<cHH",payload[2:7])
            region=region.decode("ascii")
            assert len(payload)==7+count*4 and 1<=count<=256
            values=struct.unpack("<"+"I"*count,payload[7:])
            self.blocks.append((region,index,count))
            self.memory[region].update(dict(enumerate(values,index)))
            self.pending=self.block_reply
            return len(payload)-int(self.short)
        cmd=payload.decode("ascii").strip()
        self.commands.append(cmd)
        self.pending=b"R\n" if cmd=="q" else b"K\n"
        return len(payload)
    def readline(self):
        value,self.pending=self.pending,b""
        return value

class LoaderTests(unittest.TestCase):
    def run_main(self,port):
        serial=types.SimpleNamespace(Serial=lambda *a,**kw:port,
            EIGHTBITS=8,PARITY_ODD="O",STOPBITS_ONE=1)
        with patch.dict(sys.modules,{"serial":serial}), \
             patch.object(sys,"argv",["uart_load.py","COM_TEST"]), \
             patch.object(uart_load,"read_image",return_value=[0x13,0x710d0a62]), \
             contextlib.redirect_stdout(io.StringIO()):
            uart_load.main()
    def test_blocks_byte_order_and_tail(self):
        port=BoardPort(); loader=uart_load.Loader(port)
        words=[0,0x710d0a62,0xffffffff,0x80000000]*129
        progress=[]
        loader.program("i",words,lambda n,total:progress.append((n,total)))
        self.assertEqual(port.blocks,[("i",0,256),("i",256,256),("i",512,4)])
        self.assertEqual([port.memory["i"][n] for n in range(len(words))],words)
        self.assertEqual(progress[-1],(516,516))
        self.assertEqual(port.commands,[]) # No per-word commands or readback.
    def test_full_capacity_and_regions(self):
        port=BoardPort(); loader=uart_load.Loader(port)
        loader.program("i",[0x13]*16384); loader.program("d",[0]*32768)
        self.assertEqual(len(port.blocks),192)
        self.assertEqual(port.memory["d"][32767],0)
    def test_runs_only_after_both_regions(self):
        port=BoardPort(); self.run_main(port)
        self.assertEqual(port.commands,["r","q"])
        self.assertEqual([b[0] for b in port.blocks],["i","d"])
    def test_failure_never_runs_or_retries(self):
        for reply in (b"E\n",b"K",b"",b"unexpected\n"):
            port=BoardPort(reply)
            with self.assertRaises(RuntimeError): self.run_main(port)
            self.assertNotIn("q",port.commands)
            self.assertEqual(len(port.blocks),1)
        port=BoardPort(short=True)
        with self.assertRaisesRegex(RuntimeError,"Incomplete block"):
            self.run_main(port)
        self.assertNotIn("q",port.commands)
    def test_length_and_selector(self):
        loader=uart_load.Loader(BoardPort())
        for region,words in (("x",[0]),("i",[]),("i",[0]*16385),("d",[0]*32769)):
            with self.assertRaises(ValueError): loader.program(region,words)
    def test_image_validation(self):
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/"image.mem"
            path.write_text("00000013\nabcdef01\n",encoding="ascii")
            self.assertEqual(uart_load.read_image(path,2),[0x13,0xabcdef01])
            with self.assertRaises(ValueError): uart_load.read_image(path,3)
            path.write_text("00000013\nzzzzzzzz\n",encoding="ascii")
            with self.assertRaises(ValueError): uart_load.read_image(path,2)
if __name__=="__main__": unittest.main()
