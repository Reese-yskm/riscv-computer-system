RISCV_PREFIX ?= riscv64-unknown-elf-
CC      := $(RISCV_PREFIX)gcc
OBJDUMP := $(RISCV_PREFIX)objdump
READELF := $(RISCV_PREFIX)readelf
PYTHON  ?= python3

OUT := build
ELF := $(OUT)/main.elf
AM_SOURCES := $(wildcard am/platform/nexysa7/*.c) $(wildcard am/klib/*.c) $(wildcard am/assets/*.c) \
              $(wildcard am/apps/typing/*.c) $(wildcard am/apps/dhrystone/*.c)
AM_OBJS := $(patsubst %.c,$(OUT)/%.o,$(AM_SOURCES))
OBJS := main.o sys.o key.o uart.o shell.o about.o boot.o launcher.o mario.o maze.o editor.o input.o audio.o eval.o startup.o $(AM_OBJS)

ARCH := -march=rv32im -mabi=ilp32 -mcmodel=medany -mstrict-align \
        -mno-relax -msmall-data-limit=0
CFLAGS := $(ARCH) -O1 -g -Wall -Wextra -Wshadow -Wconversion \
          -ffreestanding -fno-builtin -fno-common -fno-pic -fno-pie \
          -fno-stack-protector -fno-unwind-tables \
          -fno-asynchronous-unwind-tables
CFLAGS += -I. -Iam/include -DARCH_H=\"arch/riscv.h\"
LDFLAGS := $(ARCH) -fno-pie -no-pie -nostdlib -nostartfiles -nodefaultlibs \
           -Wl,-T,sections.ld -Wl,-Map,$(OUT)/main.map \
           -Wl,--no-relax -Wl,--build-id=none -Wl,-e,entry

.PHONY: all clean check
all: $(OUT)/main.dump $(OUT)/instruction.mem $(OUT)/data.mem

check:
	$(CC) --version
	$(OBJDUMP) --version
	$(PYTHON) --version

$(OUT):
	mkdir -p $(OUT)

main.o: main.c sys.h am/include/am-graphics.h
	$(CC) $(CFLAGS) -c $< -o $@
sys.o: sys.c sys.h
	$(CC) $(CFLAGS) -c $< -o $@
key.o: key.c sys.h
	$(CC) $(CFLAGS) -c $< -o $@
uart.o: uart.c sys.h
	$(CC) $(CFLAGS) -c $< -o $@
shell.o: shell.c sys.h am_apps.h eval.h
	$(CC) $(CFLAGS) -c $< -o $@
mario.o: mario.c mario/api.h sys.h ddr_video.h
	$(CC) $(CFLAGS) -c $< -o $@
boot.o launcher.o: launcher.h
boot.o: am_apps.h
about.o boot.o launcher.o: %.o: %.c sys.h ddr_video.h
	$(CC) $(CFLAGS) -c $< -o $@
maze.o: maze.c maze_view.h sys.h am/include/nexysa7.h am/include/am-graphics.h
	$(CC) $(CFLAGS) -c $< -o $@
editor.o input.o audio.o: %.o: %.c sys.h
	$(CC) $(CFLAGS) -c $< -o $@
eval.o: eval.c eval.h sys.h
	$(CC) $(CFLAGS) -c $< -o $@
startup.o: startup.S
	$(CC) $(ARCH) -fno-pic -fno-pie -g -c $< -o $@

$(OUT)/am/%.o: am/%.c sys.h ddr_video.h cache.h $(wildcard am/include/*.h)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

$(ELF): $(OBJS) sections.ld | $(OUT)
	$(CC) $(LDFLAGS) $(OBJS) -lgcc -o $@
	$(READELF) -h -S $@

$(OUT)/main.dump: $(ELF)
	$(OBJDUMP) -d -M no-aliases $< > $@

$(OUT)/instruction.mem: $(ELF) gen_mem.py
	$(PYTHON) gen_mem.py $(ELF) --out-dir $(OUT) \
	  --imem-bytes 65536 --dmem-bytes 131072

$(OUT)/data.mem: $(OUT)/instruction.mem
	@test -f $@

clean:
	rm -f *.o
	rm -rf $(OUT)
