NASM      ?= nasm
LD        ?= ld
GRUB_MKRESCUE ?= grub-mkrescue
BUILD     := build
NASMFLAGS ?= -f elf64 -g -F dwarf
ISO_ROOT  := $(BUILD)/iso

ASM_SOURCES := \
    boot/boot.asm \
    kernel/main.asm \
    kernel/screen.asm \
    kernel/keyboard.asm \
    kernel/interrupts.asm \
    kernel/memory.asm \
    kernel/vm.asm \
    kernel/process.asm \
    kernel/memory_test.asm \
    kernel/fs.asm \
    kernel/runner.asm \
    kernel/editor.asm \
    kernel/shell.asm \
    kernel/usb.asm \
    kernel/exceptions.asm \
    kernel/usb_uhci.asm \
    kernel/usb_ohci.asm \
    kernel/usb_ehci.asm \
    kernel/usb_msc.asm \
    kernel/blockdev.asm \
    kernel/fat32.asm \
    kernel/nasm_vm.asm
OBJECTS := $(patsubst %.asm,$(BUILD)/%.o,$(ASM_SOURCES))

.PHONY: all kernel iso clean check
all: iso

kernel: $(BUILD)/asmp-kernel.elf

$(BUILD)/%.o: %.asm
	@mkdir -p $(dir $@)
	$(NASM) $(NASMFLAGS) $< -o $@

$(BUILD)/asmp-kernel.elf: $(OBJECTS) linker.ld
	$(LD) -m elf_x86_64 -nostdlib -z max-page-size=0x1000 -T linker.ld -o $@ $(OBJECTS)

iso: $(BUILD)/asmp-os.iso

$(BUILD)/asmp-os.iso: $(BUILD)/asmp-kernel.elf grub/grub.cfg
	mkdir -p $(ISO_ROOT)/boot/grub
	cp $(BUILD)/asmp-kernel.elf $(ISO_ROOT)/boot/asmp-kernel.elf
	cp grub/grub.cfg $(ISO_ROOT)/boot/grub/grub.cfg
	$(GRUB_MKRESCUE) -o $@ $(ISO_ROOT)

check: $(BUILD)/asmp-kernel.elf
	grub-file --is-x86-multiboot2 $(BUILD)/asmp-kernel.elf
	@echo "Multiboot2 header check passed."

clean:
	rm -rf $(BUILD)
