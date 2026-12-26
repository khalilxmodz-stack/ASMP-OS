# ASMP-OS

**Assembly Programming OS** — a NASM-first experimental operating-system kernel written from scratch for x86_64 PCs.

> Status: experimental, text-mode x86_64 kernel. The GitHub Actions pipeline builds a bootable ISO and tests memory management, the NASM subset VM, USB Mass Storage and FAT32 persistence in QEMU.

## Project direction: text mode only

ASMP-OS is designed as a keyboard-driven, text-mode operating system with a shell and text tools. **A graphical desktop, GUI, window manager, or graphical application environment is not planned.** The VGA text console is intentional, not a temporary GUI placeholder.

## Current kernel features

- Multiboot2 bootstrap with CPUID/Long Mode detection and an initial identity map of physical addresses 0..4 GiB using 2 MiB pages.
- Virtual-memory manager with on-demand 2 MiB-to-4 KiB page-table splitting, 4 KiB map/unmap/translate APIs, and private user-space page-table roots that share only the supervisor kernel identity map.
- NXE detection and activation where supported; kernel .text is read-only/executable, .rodata is read-only/NX, and .data/.bss are writable/NX. CR0.WP enforces read-only mappings.
- NASM x86_64 kernel, VGA text console and command shell.
- Multiboot2 memory-map parsing with validation of tag boundaries and memory-map entry sizes.
- Physical Memory Manager (PMM) with a 4 GiB frame bitmap, reserved-memory tracking, zeroed alloc_page(), validated free_page() and double-free rejection.
- Page-backed kernel heap: kmalloc() obtains contiguous page runs from the PMM, uses 16-byte-aligned boundary-tag blocks, and supports kfree() with adjacent-block coalescing and double-free rejection.
- Kernel, low-memory, Multiboot2 information and Multiboot2 module ranges are excluded from the free-page pool.
- TSS with RSP0 and separate IST stacks for Double Fault, General Protection Fault and Page Fault handling.
- Fixed-size process/task table and a cooperative round-robin scheduler with per-task kernel stacks and callee-saved context switching.
- Independent user address-space roots, a Ring 3 entry path using IRETQ, and an int 0x80 system-call gate for a user-mode write/exit self-test.
- IDT entries and fatal CPU-exception diagnostics for vectors 0–31; Page Fault output includes CR2.
- 8259 PIC remapping and a keyboard IRQ1 entry stub with aligned register-preserving dispatch.
- Legacy 8042/PS/2 keyboard initialization, 128-byte scan-code queue, Set-1 US keymap, Shift/Caps/Ctrl/Alt state, F1-F12 and navigation tokens.
- Temporary RAMFS (16 files, 32-byte names, 4 KiB per file).
- Shell commands: help, clear, ls, cat, edit, run, usb, about.
- PCI discovery for UHCI/OHCI (USB 1.x) and EHCI (USB 2.0), with an initial EHCI control/bulk transfer and high-speed root-port enumeration path.
- USB Mass Storage BOT, SCSI INQUIRY/READ CAPACITY, READ(10)/WRITE(10) and a checked 512-byte block-device layer.
- FAT32 superfloppy/MBR mount, FAT-chain traversal and root-directory 8.3 file create/read/write for files up to 4096 bytes.
- ASMP Editor F2 saves to mounted USB FAT32, falling back to temporary RAMFS. F5 calls a built-in NASM-syntax subset assembler and safe x86-64 VM.
- Full official NASM is available as a host-side assembler: assemble flat binaries or ELF64 objects, including macros and memory operands. The in-kernel F5 engine remains a restricted, non-privileged educational subset.

## Memory-management API

The current bootstrap maps the first 4 GiB identically, so the PMM only returns page frames below 4 GiB.

| API | Contract |
|---|---|
| alloc_page() | Returns a zeroed, 4096-byte-aligned physical address, or 0 when no frame is available. |
| free_page(address) | Returns 1 on success and 0 for an invalid, reserved, unowned or already-freed page. |
| kmalloc(bytes) | Returns a 16-byte-aligned pointer backed by real contiguous physical pages, or 0 on failure. |
| kfree(pointer) | Returns 1 when a live heap allocation is released and 0 for NULL, foreign, interior, or already-freed pointers. Freed blocks are coalesced and reused. |

The heap uses boundary tags within contiguous page-backed chunks. kfree() makes blocks reusable and coalesces adjacent free blocks. Empty heap chunks currently remain owned by the heap rather than being returned to the PMM. The PMM distinguishes allocated pages from reserved pages, so callers cannot accidentally return the kernel image or boot structures through free_page().

## Build

On Ubuntu/Debian:

~~~sh
sudo apt update
sudo apt install nasm binutils grub-pc-bin xorriso mtools
make clean iso
~~~

Outputs:
- build/asmp-os.iso
- build/asmp-kernel.elf

GitHub Actions uploads the ISO and kernel ELF, plus the NASM smoke-test binary and QEMU logs.

## Automated tests

The CI workflow boots the same ISO under QEMU with **32 MiB, 64 MiB, 128 MiB and 512 MiB** of RAM. The memory self-test checks:

- Allocation of distinct, aligned, zeroed pages.
- Write/read validation, normal release and double-free rejection.
- Page-backed kmalloc() alignment and writability.
- kfree() reuse, coalescing, invalid-free and double-free handling.
- A 4 KiB virtual mapping, translation and unmapping round trip.
- Exhaustion behavior: alloc_page() must return 0 when no free frames remain.
- Recovery: all test frames are returned and the original free-page count is restored.

The 64 MiB run also attaches a disposable USB Mass Storage image and checks EHCI, FAT32 create/write/read/compare and host-side readback. QEMU tests do not replace testing on physical USB controllers and real hardware.

## Hardware validation

**Physical-hardware boot validation is pending.** The currently published verification is the automated QEMU boot/test matrix in GitHub Actions. No physical-PC model, firmware configuration, or hardware boot log has yet been recorded in this repository. Please do not interpret QEMU success as proof of a successful physical-hardware boot.

To record a real-hardware test, add the exact PC/motherboard model, CPU, firmware mode (Legacy BIOS or UEFI/CSM), boot medium, test date, and a photograph or serial/debug log to a release or the hardware-test report.

## Important limitations

### Memory and paging

- The allocator is limited to the first 4 GiB because that is the region identity-mapped by the bootstrap. Physical RAM above 4 GiB is ignored.
- The bootstrap still identity-maps the first 4 GiB. The VM manager splits only the 2 MiB regions that need 4 KiB granularity; it is not yet a general-purpose physical-memory manager and RAM above 4 GiB is ignored.
- NX is enabled only on CPUs that advertise the NX feature. Without NX, the kernel still applies read-only text/rodata mappings, but execute-disable protection is unavailable.
- Kernel page tables currently share the supervisor identity map. The process self-test demonstrates one independent user address space; a general ELF loader and process reaper are not implemented yet.
- The scheduler is cooperative: tasks yield explicitly. Preemptive time slicing, timer IRQ scheduling, complete per-process kernel stacks for concurrent user processes, and a stable public syscall ABI remain future work.
- The heap coalesces and reuses free blocks, but does not yet return completely empty chunks to the PMM and does not provide slab caches. Large allocations still need contiguous physical pages.

### USB and persistent storage

EHCI has an initial asynchronous control/bulk path. It resets direct high-speed root ports, reads descriptors, searches for a Mass Storage BOT interface, and attempts SCSI INQUIRY/READ CAPACITY before registering sector callbacks. QEMU CI includes a disposable EHCI mass-storage test image. UHCI/OHCI currently initialize idle schedules and receive EHCI full/low-speed companion handoff; their own enumeration and transfer backends are not implemented. Hub support, BOT reset recovery, multi-device handling and hardware recovery remain incomplete.

FAT32 currently supports root-directory 8.3 names only, without subdirectories or long filenames. Physical flash-drive compatibility is not yet validated; do not use important USB media with this prototype. See docs/USB-STORAGE.md.

The host-controller bring-up assumes controller registers and DMA pages are identity-mapped below the first GiB and DMA addresses fit below 4 GiB. EHCI BIOS ownership handoff, transfer recovery, hubs and USB hotplug remain unfinished.

### NASM and the editor

The in-kernel F5 action uses a built-in **NASM-syntax subset assembler** that emits actual x86-64 instruction bytes and runs them in a restricted virtual CPU. It supports BITS 64, basic section/global/label lines, mov immediate to RAX/RBX/RCX/RDX, add/sub rax with an immediate, inc/dec rax, xor rax/rax, nop, hlt and ret. It is not the full official NASM assembler. The VM does not execute user bytes with kernel privilege.

For the complete official NASM assembler on the development host (flat binary or ELF64 object):

~~~sh
./tools/asmp-nasm-assemble.sh elf64 examples/nasm_full_smoke.asm build/nasm_full_smoke.o
./tools/asmp-nasm-assemble.sh bin examples/nasm_smoke.asm build/nasm_smoke.bin
~~~

The full assembler is not yet ported into the running kernel. F5 continues to use the safe in-kernel subset; see docs/NASM-INTEGRATION.md.

### Hardware compatibility

A CPU with CPUID and x86_64 Long Mode is required. Not every Pentium 4 model supports Long Mode. Keyboard input currently targets a legacy PS/2 controller; USB keyboards and non-US layouts are not implemented.

## Shell quick start

At the ASMP> prompt:

~~~text
help
edit hello.asm
~~~

Type the ASM-Lite example in docs/ASM-LITE.md. F2 saves to the mounted USB FAT32 root directory when available (8.3 names, up to 4 KiB); without a supported FAT32 volume it falls back to RAMFS. F5 runs the built-in NASM-syntax subset, and ESC returns to the shell.

## Architecture and development notes

- Keyboard and exception handling: docs/KEYBOARD-INTERRUPTS.md
- USB storage implementation plan and current status: docs/USB-STORAGE.md
- Real NASM integration status: docs/NASM-INTEGRATION.md
- Kernel architecture: docs/ARCHITECTURE.md

## Roadmap

1. Add a higher-half kernel, full physical-memory support above 4 GiB, page-table reclamation, and per-process address-space isolation.
2. Add preemptive timer-driven scheduling, complete process teardown, ELF loading, and a stable validated system-call ABI.
3. Complete UHCI/OHCI enumeration, USB hub support, BOT recovery, hotplug, and physical-hardware testing.
4. Extend FAT32 with subdirectories, VFAT long filenames, directory creation/removal, and consistency checks.
5. Keep the official NASM assembler available as the complete host-side toolchain; replacing the in-kernel educational subset requires a dedicated port/integration project.
6. Add keyboard layouts and a full terminal line editor.

**The project will remain text-mode; a GUI is outside its intended scope.**

## License

ASMP-OS is released under **The Unlicense**. The source is dedicated to the public domain to the extent permitted by law. See [LICENSE](LICENSE) and [unlicense.org](https://unlicense.org).
