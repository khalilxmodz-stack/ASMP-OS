# ASMP-OS

**Assembly Programming OS** — a NASM-first experimental x86_64 kernel built from scratch.

> Status: experimental x86_64 kernel prototype. CI builds a bootable ISO and verifies USB BOT + FAT32 file persistence in QEMU. Physical flash-drive compatibility is not yet validated; the in-kernel assembler supports a NASM syntax subset.

## Current kernel features

- Multiboot2 bootstrap with CPUID/Long Mode capability check and 4-level paging for the first GiB.
- NASM x86_64 kernel and VGA text console.
- IDT entries and fatal diagnostic handlers for CPU exception vectors 0-31.
- 8259 PIC remapping and a keyboard IRQ1 entry stub with aligned register-preserving dispatch.
- Legacy 8042/PS/2 keyboard initialization, 128-byte scan-code queue, Set-1 US keymap, Shift/Caps/Ctrl/Alt state, F1-F12 and navigation tokens.
- Early fixed-range physical page allocator and bump kernel heap.
- Temporary RAMFS (16 files, 32-byte names, 4 KiB per file).
- Shell commands: `help`, `clear`, `ls`, `cat`, `edit`, `run`, `usb`, `about`.
- PCI discovery for UHCI/OHCI (USB 1.x) and EHCI (USB 2.0); EHCI has an initial asynchronous QH/qTD control/bulk path and high-speed root-port enumeration.
- USB Mass Storage BOT CBW/data/CSW path, SCSI INQUIRY/READ CAPACITY and READ(10)/WRITE(10) sector callbacks for one EHCI high-speed device.
- Checked 512-byte USB block-device layer with sector-range validation.
- FAT32 superfloppy/MBR mount, FAT-chain traversal and root-directory 8.3 file create/read/write for files up to 4096 bytes.
- ASMP Editor F2 saves to mounted USB FAT32, falling back to temporary RAMFS when no FAT32 volume is mounted. F5 calls a built-in NASM-syntax subset assembler and safe x86-64 VM directly (no shell script).
- A real NASM host-side build script compiles standalone .asm sources to flat binaries.

## Important limitations

### USB and persistent storage

EHCI now has an initial asynchronous control/bulk transfer path. It resets direct high-speed root ports, reads device/configuration descriptors, searches for a Mass Storage BOT interface, and attempts SCSI INQUIRY/READ CAPACITY before registering sector callbacks. QEMU CI includes a disposable EHCI mass-storage test image. UHCI/OHCI still initialize idle schedules and receive EHCI full/low-speed companion handoff; their own enumeration and transfer backends are not implemented. Hub support, BOT reset recovery, multi-device handling and hardware recovery remain incomplete.

EHCI sector reads/writes and FAT32 root-file operations are experimental and have been verified in CI against a disposable QEMU USB mass-storage image. USB 1.x Mass Storage via UHCI/OHCI is not implemented. FAT32 currently supports root-directory 8.3 names only, without subdirectories or long filenames. Physical flash-drive compatibility is not yet validated; do not use important USB media with this prototype. See [docs/USB-STORAGE.md](docs/USB-STORAGE.md).

The host-controller bring-up currently assumes controller registers and DMA pages are identity-mapped below the first GiB and DMA addresses fit below 4 GiB. EHCI BIOS ownership handoff, transfer recovery, hubs and USB hotplug remain unfinished. FAT32 MBR partition selection, root directory traversal and cluster allocation are implemented; GPT, subdirectories and long filenames are not supported.

### NASM and the editor

NASM is used to build the kernel and the CI pipeline. The in-kernel F5 action now uses a built-in **NASM-syntax subset assembler** that emits actual x86-64 instruction bytes and runs them in a restricted virtual CPU. It supports `BITS 64`, basic section/global/label lines, `mov` immediate to RAX/RBX/RCX/RDX, `add/sub rax, immediate`, `inc/dec rax`, `xor rax, rax`, `nop`, `hlt` and `ret`. This is not the full official NASM assembler: macros, branches, memory operands, data directives and arbitrary instructions are not supported. The VM does not execute user bytes with kernel privilege.

For real NASM compilation from the development environment:

```sh
./tools/asmp-nasm-build.sh examples/nasm_smoke.asm build/nasm_smoke.bin
```

See [docs/NASM-INTEGRATION.md](docs/NASM-INTEGRATION.md).

### Hardware compatibility

A CPU with CPUID and x86_64 Long Mode is required. Not every Pentium 4 model supports Long Mode. The memory allocator still uses fixed physical ranges and does not parse the Multiboot memory map. Keyboard input currently targets a legacy PS/2 controller; USB keyboards and non-US layouts are not implemented.

## Build

On Ubuntu/Debian:

```sh
sudo apt update
sudo apt install nasm binutils grub-pc-bin xorriso mtools
make clean iso
```

Outputs:
- `build/asmp-os.iso`
- `build/asmp-kernel.elf`

GitHub Actions also runs a QEMU boot smoke test and uploads the ISO, kernel ELF and NASM smoke-test binary.

## Shell quick start

At the `ASMP>` prompt:

```text
help
edit hello.asm
```

Type the ASM-Lite example in [docs/ASM-LITE.md](docs/ASM-LITE.md). F2 saves to the mounted USB FAT32 root directory when available (8.3 names, up to 4 KiB); without a supported FAT32 volume it falls back to RAMFS. F5 runs the built-in NASM-syntax subset, and ESC returns to the shell.

## Architecture and development notes

- [Keyboard and exception handling](docs/KEYBOARD-INTERRUPTS.md)
- [USB storage implementation plan and current status](docs/USB-STORAGE.md)
- [Real NASM integration status](docs/NASM-INTEGRATION.md)
- [Kernel architecture](docs/ARCHITECTURE.md)

## Roadmap

1. Add TSS/IST stacks, page-fault CR2 reporting and improved exception diagnostics.
2. Add USB control/bulk transfer schedules, port reset and device enumeration for UHCI/OHCI/EHCI.
3. Implement USB Mass Storage BOT transport, SCSI capacity/read/write and block-device registration.
4. Add FAT32 subdirectories, VFAT long filenames, directory expansion, recovery and broader physical USB testing.
5. Port NASM as a standalone ASMP application and add a safe executable loader; then replace ASM-Lite F5.
6. Add keyboard layouts and a full terminal line editor.

## License

The repository currently uses a restrictive evaluation-only license. Review [LICENSE](LICENSE) before reuse or redistribution.
