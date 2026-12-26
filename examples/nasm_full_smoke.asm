; Exercise the official host-side NASM assembler, not the in-kernel F5 subset.
BITS 64
DEFAULT REL

%define ANSWER 0x41

%macro LOAD_VALUE 2
    mov %1, %2
%endmacro

section .text
global asmp_nasm_full_smoke

asmp_nasm_full_smoke:
    LOAD_VALUE rax, ANSWER
    lea rdx, [rel asmp_nasm_data]
    add rax, [rdx]
    ret

section .rodata
align 8
asmp_nasm_data:
    dq 1
