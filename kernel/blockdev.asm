BITS 64
default rel

section .text
 global blockdev_register
 global blockdev_read
 global blockdev_write
 global blockdev_present
 global blockdev_get_sector_count

; Register one sector device. RDI=read callback, RSI=write callback,
; RDX=sector count, ECX=bytes per sector. Only 512-byte sectors accepted.
blockdev_register:
    test rdi, rdi
    jz .register_bad
    test rsi, rsi
    jz .register_bad
    test rdx, rdx
    jz .register_bad
    cmp ecx, 512
    jne .register_bad
    mov [block_read_fn], rdi
    mov [block_write_fn], rsi
    mov [block_sector_count], rdx
    mov dword [block_sector_size], ecx
    mov byte [block_present], 1
    xor eax, eax
    ret
.register_bad:
    mov eax, -1
    ret

; RDI=LBA, RSI=count, RDX=buffer; callback follows the same ABI.
blockdev_read:
    push rbx
    push r12
    sub rsp, 8
    cmp byte [block_present], 1
    jne .read_bad
    test rsi, rsi
    jz .read_bad
    test rdx, rdx
    jz .read_bad
    mov rax, rdi
    add rax, rsi
    jc .read_bad
    cmp rax, [block_sector_count]
    ja .read_bad
    mov r12, [block_read_fn]
    call r12
    jmp .read_done
.read_bad:
    mov eax, -1
.read_done:
    add rsp, 8
    pop r12
    pop rbx
    ret

blockdev_write:
    push rbx
    push r12
    sub rsp, 8
    cmp byte [block_present], 1
    jne .write_bad
    test rsi, rsi
    jz .write_bad
    test rdx, rdx
    jz .write_bad
    mov rax, rdi
    add rax, rsi
    jc .write_bad
    cmp rax, [block_sector_count]
    ja .write_bad
    mov r12, [block_write_fn]
    call r12
    jmp .write_done
.write_bad:
    mov eax, -1
.write_done:
    add rsp, 8
    pop r12
    pop rbx
    ret

blockdev_present:
    movzx eax, byte [block_present]
    ret

; Return registered device capacity in sectors (RAX).
blockdev_get_sector_count:
    mov rax, [block_sector_count]
    ret

section .bss
align 8
block_read_fn:     resq 1
block_write_fn:    resq 1
block_sector_count:resq 1
block_sector_size: resd 1
block_present:     resb 1
