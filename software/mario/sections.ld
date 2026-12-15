OUTPUT_FORMAT("elf32-littleriscv")
OUTPUT_ARCH(riscv)
ENTRY(mario_entry)
MEMORY { APP (rwx) : ORIGIN = 0x86000000, LENGTH = 8M }
SECTIONS {
 .text : { KEEP(*(.text.entry)) *(.text .text.*) . = ALIGN(16); } > APP
 .rodata : { *(.rodata .rodata.* .srodata .srodata.*) . = ALIGN(16); } > APP
 .data : { *(.data .data.* .sdata .sdata.*) . = ALIGN(16); } > APP
 _load_end = .;
 .bss (NOLOAD) : {
  _bss_start = .; *(.bss .bss.* .sbss .sbss.*) *(COMMON)
  . = ALIGN(16); _bss_end = .;
 } > APP
 .frame_work (NOLOAD) : { *(.frame_work) . = ALIGN(16); } > APP
 .stack (NOLOAD) : { . += 65536; _stack_top = .; } > APP
 ASSERT(_stack_top < 0x86800000, "Mario DDR overflow")
 /DISCARD/ : { *(.comment .note* .eh_frame* .riscv.attributes) }
}
