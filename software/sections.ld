OUTPUT_FORMAT("elf32-littleriscv")
OUTPUT_ARCH(riscv)
ENTRY(entry)
MEMORY {
  IMEM (rx)  : ORIGIN = 0x00000000, LENGTH = 64K
  DMEM (rwx) : ORIGIN = 0x00100000, LENGTH = 128K
}
SECTIONS {
  . = ORIGIN(IMEM);
  .text : {
    KEEP(*(.text.entry))
    *(.text .text.*)
    *(.init) *(.fini)
    . = ALIGN(4);
  } > IMEM
  _text_start = ADDR(.text);
  _text_end = ADDR(.text) + SIZEOF(.text);

  . = ORIGIN(DMEM);
  .rodata : {
    *(.rodata .rodata.*)
    *(.srodata .srodata.*)
    . = ALIGN(4);
  } > DMEM
  .data : {
    *(.data .data.*)
    *(.sdata .sdata.*)
    . = ALIGN(4);
  } > DMEM
  .bss (NOLOAD) : {
    . = ALIGN(4);
    _bss_start = .;
    *(.sbss .sbss.*)
    *(.bss .bss.*)
    *(COMMON)
    . = ALIGN(4);
    _bss_end = .;
  } > DMEM
  _stack_top = 0x00120000;
  _stack_bottom = 0x0011F000;
  _end = _bss_end;

  /DISCARD/ : {
    *(.comment) *(.note .note.*)
    *(.eh_frame .eh_frame.*)
    *(.riscv.attributes)
  }
  ASSERT(SIZEOF(.text) <= LENGTH(IMEM), "IMEM overflow (64 KiB)")
  ASSERT(_bss_end <= _stack_bottom, "DMEM/BSS overlaps reserved stack")
}
