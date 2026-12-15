PREFIX ?= riscv64-unknown-elf-
ROM_SOURCE ?= /mnt/d/PA-assets/ics2026/am-kernels/kernels/litenes/src/mario-rom.c
CC := $(PREFIX)gcc
OBJCOPY := $(PREFIX)objcopy
ARCH := -march=rv32im -mabi=ilp32 -mcmodel=medany -mstrict-align -mno-relax -msmall-data-limit=0
CFLAGS := $(ARCH) -O2 -g -Wall -Wextra -Wno-unused-parameter -Wno-sign-compare -ffreestanding -fno-builtin -fno-common -fno-pic -fno-pie -fno-stack-protector -fno-unwind-tables -fno-asynchronous-unwind-tables -I../am/include -I. -Icore -DARCH_H=\"arch/riscv.h\"
SOURCES := $(filter-out core/main.c,$(wildcard core/*.c)) runtime.c ../am/klib/string.c ../am/klib/stdio.c
OBJECTS := $(patsubst %.c,build/%.o,$(filter-out ../%,$(SOURCES))) build/string.o build/stdio.o build/entry.o build/mario-rom.o
all: build/mario.bin build/index.bin
build/%.o: %.c api.h
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@
build/string.o build/stdio.o: build/%.o: ../am/klib/%.c
	mkdir -p build
	$(CC) $(CFLAGS) -c $< -o $@
build/mario-rom.o: $(ROM_SOURCE)
	mkdir -p build
	$(CC) $(CFLAGS) -c "$<" -o $@
build/entry.o: entry.S
	mkdir -p build
	$(CC) $(ARCH) -c $< -o $@
build/mario.elf: $(OBJECTS) sections.ld
	$(CC) $(ARCH) -nostdlib -no-pie -Wl,--build-id=none,--no-relax,-T,sections.ld,-Map,build/mario.map $(OBJECTS) -lgcc -o $@
build/mario.bin: build/mario.elf
	$(OBJCOPY) -O binary $< $@
build/index.bin: build/mario.bin
	python3 make_index.py
clean:
	rm -rf build
.PHONY: all clean
