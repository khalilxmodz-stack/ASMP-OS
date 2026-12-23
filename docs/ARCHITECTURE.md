# ASMP-OS architecture (prototype)

## Boot path
1. GRUB loads the ELF64 kernel through Multiboot2.
2. `boot/boot.asm` receives the hand-off in 32-bit protected mode.
3. The bootstrap creates four-level paging with 2 MiB pages for the first GiB, enables PAE and long mode, and jumps to 64-bit code.
4. The bootstrap selects the kernel stack and calls `kernel_main` using the x86_64 System V calling convention.

## Kernel modules
- `screen.asm`: VGA text output (80x25), newline, backspace, scrolling and hexadecimal output.
- `interrupts.asm`: IDT setup, legacy PIC remapping and IRQ1 entry stub.
- `keyboard.asm`: PS/2 scan-code queue and a basic US translation table.
- `memory.asm`: fixed-range physical page allocator and bump heap.
- `fs.asm`: fixed-size RAM filesystem, not persistent.
- `shell.asm`: line-oriented command interpreter.
- `editor.asm`: text editor with F2 save and F5 run.
- `runner.asm`: limited interpreter for the ASM-Lite instruction subset.
- `usb.asm`: PCI class-code discovery only; it does not access flash-drive contents.

## ABI
Integer/pointer arguments begin in RDI, RSI, RDX, RCX, R8 and R9; return values use RAX. Callee-saved registers are preserved by routines that use them.

## Constraints
The first GiB is identity-mapped. The allocator does not yet use the Multiboot memory map, track free pages, or verify that each fixed range is backed by RAM. There is no userspace or privilege-separated process model yet.
