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
    mov ebp, eax                 ; preserve Multiboot2 boot magic
    mov esi, ebx                 ; preserve Multiboot2 information pointer

    ; Verify CPUID and the extended Long Mode feature before changing mode.
    pushfd
    pop eax
    mov ecx, eax
    xor eax, 1 << 21
    push eax
    popfd
    pushfd
    pop eax
    push ecx
    popfd
    xor eax, ecx
    test eax, 1 << 21
    jz no_long_mode

    mov eax, 0x80000000
    cpuid
    cmp eax, 0x80000001
    jb no_long_mode
    mov eax, 0x80000001
    cpuid
    test edx, 1 << 29
    jz no_long_mode

    mov edi, pml4_table
    xor eax, eax
    mov ecx, (4096 * 6) / 4
    rep stosd

    mov eax, pdpt_table
    or eax, 0x03
    mov [pml4_table], eax
    mov eax, page_directory0
    or eax, 0x03
    mov [pdpt_table + 0], eax
    mov eax, page_directory1
    or eax, 0x03
    mov [pdpt_table + 8], eax
    mov eax, page_directory2
    or eax, 0x03
    mov [pdpt_table + 16], eax
    mov eax, page_directory3
    or eax, 0x03
    mov [pdpt_table + 24], eax

    ; Four contiguous page directories map physical 0..4 GiB with 2 MiB pages.
    mov edi, page_directory0
    mov eax, 0x00000083       ; P | RW | PS in low dword of each 2 MiB PDE
    xor edx, edx
    mov ecx, 2048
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

no_long_mode:
    mov edi, 0xB8000
    mov esi, no_lm_message
    mov ah, 0x4F
.no_lm_print:
    lodsb
    test al, al
    jz .no_lm_halt
    mov [edi], ax
    add edi, 2
    jmp .no_lm_print
.no_lm_halt:
    cli
    hlt
    jmp .no_lm_halt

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

    ; kernel_main follows the System V ABI: RDI=boot magic, RSI=MBI pointer.
    mov edi, ebp
    xor ebp, ebp
    call kernel_main
.hang:
    cli
    hlt
    jmp .hang

section .rodata align=8
no_lm_message: db 'ASMP-OS requires CPU Long Mode (x86_64).',0
gdt64_pointer:
    dw gdt64_end - gdt64 - 1
    dd gdt64

section .data align=8
gdt64:
    dq 0
    dq 0x00AF9A000000FFFF       ; kernel code, selector 0x08
    dq 0x00CF92000000FFFF       ; kernel data, selector 0x10
global gdt64_tss_descriptor
gdt64_tss_descriptor:
    dq 0
    dq 0                        ; 64-bit TSS descriptor, selector 0x18
    dq 0x00CFF2000000FFFF       ; user data, selector 0x2B
    dq 0x00AFFA000000FFFF       ; user code, selector 0x33
gdt64_end:

section .bss align=4096
align 4096
global pml4_table
pml4_table:       resb 4096
align 4096
global pdpt_table
pdpt_table:       resb 4096
align 4096
page_directory0:  resb 4096
page_directory1:  resb 4096
page_directory2:  resb 4096
page_directory3:  resb 4096
align 16
boot_stack:     resb 16384
boot_stack_top:
