BITS 64
section .text
global _start
_start:
    mov rax, 0x61
    add rax, 1
    ret
