# ASMP-OS architecture

## Boot path

1. GRUB loads the ELF64 kernel through Multiboot2.
2. boot/boot.asm receives the Multiboot2 boot magic in EAX and the information pointer in EBX while in 32-bit protected mode.
3. The bootstrap creates four-level paging with 2 MiB pages for physical addresses 0..4 GiB, enables PAE and long mode, and jumps to 64-bit code.
4. kernel_main receives the boot magic in RDI and the Multiboot2 information pointer in RSI.
5. memory_init validates the Multiboot2 information block, parses memory-map tag type 6 and releases only full pages from type-1 usable ranges.
6. The PMM then reserves the first MiB, the complete linker-delimited kernel image, the Multiboot2 information block and any module ranges before exposing alloc_page() and free_page().
7. The kernel heap gets contiguous page runs from the PMM. Those frames are usable at their physical addresses because the bootstrap currently identity maps the first 4 GiB.
8. interrupts_init builds a 64-bit TSS descriptor, loads TR, installs the IDT and assigns IST1/IST2/IST3 to Double Fault, General Protection Fault and Page Fault handlers.

## Kernel modules

- screen.asm: VGA text output (80x25), newline, backspace, scrolling and hexadecimal output.
- memory.asm: Multiboot2 memory-map parser, reserved-range tracking, frame bitmaps, page allocation/release and page-backed bump heap.
- memory_test.asm: optional CI stress test for page allocation, double-free rejection, heap backing and full-memory exhaustion/recovery.
- interrupts.asm: TSS, three dedicated IST stacks, IDT setup, legacy PIC remapping, IRQ1 entry stub and DPL3 int 0x80 gate.
- process.asm: fixed-size task table, per-task kernel stacks, cooperative round-robin context switching, independent user address-space execution and write/exit syscall self-test.
- exceptions.asm: fatal exception stubs for vectors 0–31, error-code display, RIP reporting and CR2 reporting for Page Fault.
- keyboard.asm: PS/2 scan-code queue and a basic US translation table.
- fs.asm: fixed-size RAM filesystem, not persistent.
- shell.asm: line-oriented command interpreter.
- editor.asm: text editor with F2 save and F5 run.
- runner.asm / nasm_vm.asm: ASM-Lite interpreter and NASM-syntax subset assembler/VM.
- usb*.asm, blockdev.asm, fat32.asm: experimental controller, mass-storage and FAT32 support.

## Memory allocator contracts

- alloc_page() returns a zeroed, 4 KiB-aligned physical frame below 4 GiB, or zero on exhaustion.
- free_page() accepts only frames marked as owned by alloc_page; it rejects unaligned pointers, reserved pages and double frees.
- kmalloc() requests contiguous runs of physical frames, exposes them through the identity mapping and returns 16-byte-aligned pointers.
- kmalloc() is currently a bump allocator without kfree(). Heap allocations are not individually reclaimable.
- Physical RAM beyond 4 GiB is ignored until the bootstrap page tables and virtual-memory manager support it.

## Current protection boundary

The VM manager splits kernel sections into 4 KiB PTEs, applies read-only/NX protections where supported, and enables CR0.WP. Per-process PML4 roots share the supervisor kernel identity map and can host user pages in a separate virtual region. The current Ring 3 path is a bounded self-test, not a production executable loader. The scheduler is cooperative and does not preempt tasks on a timer. Physical memory remains limited to the first 4 GiB.

## ABI

Integer/pointer arguments begin in RDI, RSI, RDX, RCX, R8 and R9; return values use RAX. Callee-saved registers are preserved by routines that use them.

The current educational int 0x80 ABI uses RAX=1 for exit(status in RDI) and RAX=2 for writing one character from RDI. It is a test ABI only and is not yet a stable userspace contract.
