; ASMP-OS x86_64 bootstrap.
; GRUB enters in 32-bit protected mode through Multiboot2.
BITS 32

section .multiboot align=8
mb2_header:
    dd 0xE85250D6
    dd 0
    dd mb2_header_end - mb2_header
    dd -(0xE85250D6 + (mb2_header_end - mb2_header))
    dw 0
    dw 0
    dd 8
mb2_header_end:

section .text.boot
 global _start
 extern kernel_main

_start:
    cli
    cld
    mov ebp, eax
    mov esi, ebx

    mov edi, pml4_table
    xor eax, eax
    mov ecx, (4096 * 3) / 4
    rep stosd

    mov eax, pdpt_table
    or eax, 0x03
    mov [pml4_table], eax
    mov eax, page_directory
    or eax, 0x03
    mov [pdpt_table], eax

    mov edi, page_directory
    xor eax, eax
    mov edx, 0x00000083
    mov ecx, 512
.map_pages:
    mov [edi], eax
    mov [edi + 4], edx
    add eax, 0x00200000
    adc edx, 0
    add edi, 8
    loop .map_pages

    ; Load the physical address of the top-level page table before enabling paging.
    mov eax, pml4_table
    mov cr3, eax

    mov eax, cr4
    or eax, 1 << 5
    mov cr4, eax
    mov ecx, 0xC0000080
    rdmsr
    or eax, 1 << 8
    wrmsr

    lgdt [gdt64_pointer]
    mov eax, cr0
    or eax, 1 << 31
    mov cr0, eax
    jmp 0x08:long_mode_entry

BITS 64
long_mode_entry:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    xor eax, eax
    mov fs, ax
    mov gs, ax
    mov rsp, boot_stack_top
    and rsp, -16
    mov edi, ebp
    xor ebp, ebp
    call kernel_main
.hang:
    cli
    hlt
    jmp .hang

section .rodata align=8
gdt64:
    dq 0
    dq 0x00AF9A000000FFFF
    dq 0x00CF92000000FFFF
gdt64_end:
gdt64_pointer:
    dw gdt64_end - gdt64 - 1
    dd gdt64

section .bss align=4096
align 4096
pml4_table:      resb 4096
align 4096
pdpt_table:      resb 4096
align 4096
page_directory: resb 4096
align 16
boot_stack:     resb 16384
boot_stack_top:
