# ASMP-OS

**Assembly Programming OS** — a NASM-first experimental x86_64 kernel built from scratch.

> Status: experimental kernel prototype. CI assembles the kernel, creates a bootable ISO and runs a QEMU boot smoke test. USB flash-drive file access and an in-kernel NASM compiler are not complete.

## Current kernel features

- Multiboot2 bootstrap with CPUID/Long Mode capability check and 4-level paging for the first GiB.
- NASM x86_64 kernel and VGA text console.
- IDT entries and fatal diagnostic handlers for CPU exception vectors 0-31.
- 8259 PIC remapping and a keyboard IRQ1 entry stub with aligned register-preserving dispatch.
- Legacy 8042/PS/2 keyboard initialization, 128-byte scan-code queue, Set-1 US keymap, Shift/Caps/Ctrl/Alt state, F1-F12 and navigation tokens.
- Early fixed-range physical page allocator and bump kernel heap.
- Temporary RAMFS (16 files, 32-byte names, 4 KiB per file).
- Shell commands: `help`, `clear`, `ls`, `cat`, `edit`, `run`, `usb`, `about`.
- PCI discovery for UHCI/OHCI (USB 1.x) and EHCI (USB 2.0), with first-stage host-controller reset and DMA schedule allocation.
- BOT CBW/CSW helpers and SCSI READ(10)/WRITE(10) command-block construction.
- 512-byte block-device callback interface and FAT32 BPB validation / cluster-to-LBA calculations.
- ASMP Editor remains a small text editor. F2 saves to RAMFS; F5 currently runs the documented ASM-Lite interpreter.
- A real NASM host-side build script compiles standalone .asm sources to flat binaries.

## Important limitations

### USB and persistent storage

UHCI, OHCI and EHCI are currently at controller-initialization stage. The kernel does **not** yet enumerate USB devices, schedule control/bulk transactions, bind Mass Storage interfaces, execute BOT over real endpoints, or mount a partition. The BOT module currently builds and validates protocol packets; FAT32 currently validates the boot sector and computes basic geometry only.

Therefore USB 1.x/USB 2.0 flash-drive reads and writes are **not implemented yet**, and ASMP Editor still saves to volatile RAMFS. Do not use this prototype to write to important USB media. See [docs/USB-STORAGE.md](docs/USB-STORAGE.md).

The host-controller bring-up currently assumes controller registers and DMA pages are identity-mapped below the first GiB and DMA addresses fit below 4 GiB. EHCI BIOS ownership handoff, endpoint enumeration, transfer error recovery, MBR/GPT partition selection, FAT directory traversal and FAT cluster allocation remain unfinished.

### NASM and the editor

NASM is used to build the kernel and the CI pipeline. The in-kernel F5 runner is **still ASM-Lite v0.1**, not the full NASM assembler. A full NASM runtime inside the bare-metal OS requires a standalone NASM port, file I/O, runtime allocation and an executable loader. These OS facilities are not available yet.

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

Type the ASM-Lite example in [docs/ASM-LITE.md](docs/ASM-LITE.md). F2 saves to RAMFS, F5 runs ASM-Lite, and ESC returns to the shell. Saved files disappear on reboot.

## Architecture and development notes

- [Keyboard and exception handling](docs/KEYBOARD-INTERRUPTS.md)
- [USB storage implementation plan and current status](docs/USB-STORAGE.md)
- [Real NASM integration status](docs/NASM-INTEGRATION.md)
- [Kernel architecture](docs/ARCHITECTURE.md)

## Roadmap

1. Add TSS/IST stacks, page-fault CR2 reporting and improved exception diagnostics.
2. Add USB control/bulk transfer schedules, port reset and device enumeration for UHCI/OHCI/EHCI.
3. Implement USB Mass Storage BOT transport, SCSI capacity/read/write and block-device registration.
4. Complete MBR/GPT plus FAT32 directory/file read/write and connect editor F2 to the mounted volume.
5. Port NASM as a standalone ASMP application and add a safe executable loader; then replace ASM-Lite F5.
6. Add keyboard layouts and a full terminal line editor.

## License

The repository currently uses a restrictive evaluation-only license. Review [LICENSE](LICENSE) before reuse or redistribution.
