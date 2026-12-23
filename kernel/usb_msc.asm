BITS 64
default rel
section .text
 global msc_build_cbw
 global msc_check_csw
 global msc_build_rw10

; RDI=CBW, ESI=tag, EDX=transfer size, CL=flags, R8B=LUN,
; R9=CDB source, R10B=CDB length. Returns 0/-1.
msc_build_cbw:
    push rbx
    cld
    test rdi, rdi
    jz .bad
    test r9, r9
    jz .bad
    test r10b, r10b
    jz .bad
    cmp r10b, 16
    ja .bad
    test cl, 0x7F             ; only the BOT direction bit is defined here
    jnz .bad
    cmp r8b, 15
    ja .bad
    mov rbx, rdi
    mov dword [rbx + 0], 0x43425355
    mov dword [rbx + 4], esi
    mov dword [rbx + 8], edx
    mov [rbx + 12], cl
    mov [rbx + 13], r8b
    mov [rbx + 14], r10b
    lea rdi, [rbx + 15]
    xor eax, eax
    mov ecx, 16
    rep stosb
    lea rdi, [rbx + 15]
    mov rsi, r9
    movzx ecx, r10b
    rep movsb
    xor eax, eax
    pop rbx
    ret
.bad:
    mov eax, -1
    pop rbx
    ret

; RDI=CSW, ESI=expected tag, RDX=optional residue output.
msc_check_csw:
    test rdi, rdi
    jz .csw_bad
    cmp dword [rdi + 0], 0x53425355
    jne .csw_bad
    cmp dword [rdi + 4], esi
    jne .csw_bad
    cmp byte [rdi + 12], 0
    jne .csw_bad
    test rdx, rdx
    jz .csw_no_residue
    mov eax, [rdi + 8]
    mov [rdx], eax
.csw_no_residue:
    xor eax, eax
    ret
.csw_bad:
    mov eax, -1
    ret

; RDI=10-byte CDB, RSI=LBA, EDX=sector count, ECX=0 READ / 1 WRITE.
msc_build_rw10:
    test rdi, rdi
    jz .rw_bad
    test edx, edx
    jz .rw_bad
    cmp edx, 0xFFFF
    ja .rw_bad
    mov rax, rsi
    shr rax, 32
    test eax, eax
    jnz .rw_bad
    mov byte [rdi + 0], 0x28
    test ecx, ecx
    jz .rw_opcode_ready
    mov byte [rdi + 0], 0x2A
.rw_opcode_ready:
    mov byte [rdi + 1], 0
    mov rax, rsi
    bswap eax
    mov [rdi + 2], eax
    mov byte [rdi + 6], 0
    mov ax, dx
    xchg al, ah
    mov [rdi + 7], ax
    mov byte [rdi + 9], 0
    xor eax, eax
    ret
.rw_bad:
    mov eax, -1
    ret
