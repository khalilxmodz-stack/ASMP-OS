BITS 64
default rel
section .text
 global runner_run
 extern screen_print
 extern screen_print_hex64
 extern screen_putc

runner_run:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
    xor r13d, r13d
    lea rdi, [msg_run_start]
    call screen_print
.next_line:
.skip_ws:
    mov al, [r12]
    cmp al, ' '
    je .skip_one
    cmp al, 9
    je .skip_one
    cmp al, 13
    je .skip_one
    cmp al, 10
    je .skip_one
    test al, al
    jz .finished
    cmp al, ';'
    je .advance_line
    jmp .decode
.skip_one:
    inc r12
    jmp .skip_ws
.decode:
    cmp dword [r12], 0x20766F6D
    je .op_mov
    cmp dword [r12], 0x20646461
    je .op_add
    cmp dword [r12], 0x20756273
    je .op_sub
    cmp dword [r12], 0x20636E69
    je .op_inc
    cmp dword [r12], 0x20636564
    je .op_dec
    cmp byte [r12], 'h'
    jne .unsupported
    cmp byte [r12 + 1], 'l'
    jne .unsupported
    cmp byte [r12 + 2], 't'
    je .finished
    jmp .unsupported
.op_mov:
    cmp dword [r12 + 4], 0x2C786172
    jne .unsupported
    lea rdi, [r12 + 8]
    call runner_parse_number
    mov r13, rax
    jmp .advance_line
.op_add:
    cmp dword [r12 + 4], 0x2C786172
    jne .unsupported
    lea rdi, [r12 + 8]
    call runner_parse_number
    add r13, rax
    jmp .advance_line
.op_sub:
    cmp dword [r12 + 4], 0x2C786172
    jne .unsupported
    lea rdi, [r12 + 8]
    call runner_parse_number
    sub r13, rax
    jmp .advance_line
.op_inc:
    cmp word [r12 + 4], 0x6172
    jne .unsupported
    cmp byte [r12 + 6], 'x'
    jne .unsupported
    inc r13
    jmp .advance_line
.op_dec:
    cmp word [r12 + 4], 0x6172
    jne .unsupported
    cmp byte [r12 + 6], 'x'
    jne .unsupported
    dec r13
    jmp .advance_line
.advance_line:
    mov al, [r12]
    test al, al
    jz .finished
    cmp al, 10
    je .next_after_lf
    inc r12
    jmp .advance_line
.next_after_lf:
    inc r12
    jmp .next_line
.finished:
    lea rdi, [msg_result]
    call screen_print
    mov rax, r13
    call screen_print_hex64
    mov al, 10
    call screen_putc
    jmp .runner_done
.unsupported:
    lea rdi, [msg_unsupported]
    call screen_print
.runner_done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

runner_parse_number:
    push rbx
    mov rsi, rdi
.skip_number_ws:
    cmp byte [rsi], ' '
    jne .base_check
    inc rsi
    jmp .skip_number_ws
.base_check:
    mov ebx, 10
    cmp byte [rsi], '0'
    jne .number_start
    cmp byte [rsi + 1], 'x'
    jne .number_start
    mov ebx, 16
    add rsi, 2
.number_start:
    xor eax, eax
.number_loop:
    movzx ecx, byte [rsi]
    cmp cl, '0'
    jb .number_done
    cmp cl, '9'
    jbe .decimal_digit
    cmp ebx, 16
    jne .number_done
    cmp cl, 'A'
    jb .lower_hex_check
    cmp cl, 'F'
    jbe .upper_hex_digit
.lower_hex_check:
    cmp cl, 'a'
    jb .number_done
    cmp cl, 'f'
    ja .number_done
    sub ecx, 'a' - 10
    jmp .accumulate
.upper_hex_digit:
    sub ecx, 'A' - 10
    jmp .accumulate
.decimal_digit:
    sub ecx, '0'
.accumulate:
    imul rax, rbx
    add rax, rcx
    inc rsi
    jmp .number_loop
.number_done:
    pop rbx
    ret

section .rodata
msg_run_start: db 'ASMP-ASM-Lite: executing supported instructions...',10,0
msg_result: db 'RAX = ',0
msg_unsupported: db 'Unsupported instruction. Try mov/add/sub/inc/dec rax and hlt.',10,0
