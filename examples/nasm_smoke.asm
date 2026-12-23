; Real NASM smoke test. Assembled as a flat 64-bit binary.
BITS 64
ORG 0

start:
    mov rax, 0x61
    add rax, 1
    hlt
