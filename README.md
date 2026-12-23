# ASMP-OS

**Assembly Programming OS** — an experimental, NASM-first x86_64 operating-system kernel built from scratch.

> Status: early kernel prototype in active development; successful build and boot are still awaiting verification. This is not yet a daily-use operating system and it does not yet save files to USB storage.

## Current prototype
- NASM x86_64 kernel with a Multiboot2 32-bit bootstrap that enters long mode.
- Identity mapping of the first 1 GiB using 2 MiB pages.
- VGA text output, scrolling terminal, PIC remapping and keyboard IRQ1.
- PS/2 keyboard input with a small US keyboard map.
- Early physical page allocator and bump kernel heap.
- Temporary RAM file system: up to 16 files, 32-byte names, 4 KiB per file.
- Shell commands: `help`, `clear`, `ls`, `cat`, `edit`, `run`, `usb`, `about`.
- ASMP Editor: F2 saves into RAMFS, F5 runs the supported ASM-Lite subset, ESC exits.
- PCI scan for UHCI/OHCI (USB 1.x), EHCI (USB 2.0) and xHCI controller interfaces.
- GitHub Actions workflow builds an ISO and ELF kernel when the build passes.

## Important limitations

### Assembly runner
F5 currently runs **ASMP-ASM-Lite v0.1**, a small interpreter supporting:

```asm
mov rax, 10
add rax, 5
sub rax, 2
inc rax
dec rax
hlt
```

It displays the final virtual RAX value. It is not the NASM assembler, does not assemble arbitrary .asm files, and does not execute arbitrary native code. NASM assembles the operating-system kernel during the build.

### File storage and USB
The current file system is RAM-backed; files disappear on reboot. The `usb` command scans PCI configuration space and reports controller interfaces. It does **not** initialize USB controllers, enumerate USB devices, implement USB Mass Storage BOT/SCSI, mount FAT, or write to flash drives.

Therefore USB 1.x and USB 2.0 flash-drive saving is **not implemented yet**. That requires host-controller drivers, USB enumeration, Mass Storage transport, block I/O and a persistent filesystem. See [docs/USB-STORAGE.md](docs/USB-STORAGE.md).

### Memory and hardware
The memory allocator uses fixed ranges inside the first identity-mapped GiB; it does not parse the Multiboot memory map or reclaim pages. The keyboard driver targets legacy PS/2. USB keyboards, mouse, graphics modes, SMP and complete exception/panic handling are not implemented.

A 64-bit CPU supporting Intel/AMD long mode is required. Not every Pentium 4 model supports x86_64 long mode; verify the exact CPU before testing.

## Build
On Ubuntu/Debian:

```sh
sudo apt update
sudo apt install nasm binutils grub-pc-bin xorriso mtools
make clean iso
```

Artifacts: `build/asmp-os.iso` and `build/asmp-kernel.elf`. The ISO boots the kernel; it does not yet use the USB drive as a writable data disk.

## Shell quick start
Type `help`, then `edit hello.asm`. Enter the ASM-Lite sample above. Press F2 to save in temporary RAMFS, F5 to run, and ESC to return. Use `ls`, `cat hello.asm` and `run hello.asm`.

## Roadmap
1. Stabilize Multiboot2 boot and add a QEMU smoke test.
2. Parse the Multiboot memory map; add page freeing and allocator tests.
3. Add exception handlers, panic output and robust interrupt-state handling.
4. Improve PS/2 keyboard layout handling and terminal editing.
5. Implement USB 1.x UHCI/OHCI and USB 2.0 EHCI host drivers.
6. Add USB enumeration and Mass Storage (Bulk-Only Transport + SCSI).
7. Add block-device APIs and persistent FAT32 read/write for flash drives.
8. Replace ASM-Lite with a real assembler or external-NASM workflow; isolate native code execution from the kernel.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/ASM-LITE.md](docs/ASM-LITE.md), and [docs/USB-STORAGE.md](docs/USB-STORAGE.md).

## License
The repository currently uses a restrictive evaluation-only license. Review [LICENSE](LICENSE) before reuse or redistribution.
