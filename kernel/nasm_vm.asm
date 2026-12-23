BITS 64
default rel

section .text
 global nasm_compile_run
 global nasm_vm_selftest
 extern screen_print
 extern screen_print_hex64
 extern screen_putc

; Built-in NASM-syntax assembler for a deliberately safe x86-64 subset.
; F5 assembles the editor buffer to real x86 opcode bytes, then executes those
; bytes in a tiny virtual CPU. It never jumps into user-provided kernel code.
;
; Supported source:
;   bits 64 / default rel / section .text / global NAME / labels:
;   mov rax|rbx|rcx|rdx, imm64
;   add rax, imm ; sub rax, imm
;   inc rax / dec rax / xor rax, rax / nop / hlt / ret
;   Numeric forms: decimal and 0x-prefixed hexadecimal.
;
; RDI = NUL-terminated source. Returns EAX=0 on successful assemble+run.
nasm_compile_run:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    ; Copy source to a private buffer and normalize keywords/registers.
    lea rdi, [nasm_source_buffer]
    mov rsi, r12
    xor ecx, ecx
.copy_source:
    cmp ecx, 4096
    jae .compile_error
    lodsb
    test al, al
    jz .source_copy_done
    cmp al, 'A'
    jb .source_store
    cmp al, 'Z'
    ja .source_store
    add al, 32
.source_store:
    mov [rdi + rcx], al
    inc ecx
    jmp .copy_source
.source_copy_done:
    mov byte [rdi + rcx], 0
    mov r12, rdi
    xor r14d, r14d             ; assembled byte count
    mov qword [vm_rax], 0
    mov qword [vm_rbx], 0
    mov qword [vm_rcx], 0
    mov qword [vm_rdx], 0

.source_next:
    ; Skip horizontal whitespace and empty lines.
.skip_source_space:
    mov al, [r12]
    cmp al, ' '
    je .skip_source_one
    cmp al, 9
    je .skip_source_one
    cmp al, 13
    je .skip_source_one
    cmp al, 10
    je .skip_source_one
    test al, al
    jz .source_complete
    cmp al, ';'
    je .skip_source_line
    jmp .source_line
.skip_source_one:
    inc r12
    jmp .skip_source_space

.skip_source_line:
    mov al, [r12]
    test al, al
    jz .source_complete
    inc r12
    cmp al, 10
    jne .skip_source_line
    jmp .source_next

.source_line:
    ; NASM mode and section declarations do not emit bytes.
    cmp dword [r12], 0x73746962
    je .skip_directive
    cmp dword [r12], 0x61666564
    je .skip_directive
    cmp dword [r12], 0x74636573
    je .skip_directive
    cmp dword [r12], 0x626F6C67
    je .skip_directive
    cmp dword [r12], 0x65747865
    je .skip_directive
    cmp dword [r12], 0x2067726F
    je .skip_directive

    ; A simple label line (e.g. _start:) is accepted but not addressable.
    mov r13, r12
.find_label_end:
    mov al, [r13]
    test al, al
    jz .try_instruction
    cmp al, 10
    je .try_instruction
    cmp al, ';'
    je .try_instruction
    cmp al, ':'
    je .skip_directive
    inc r13
    jmp .find_label_end

.try_instruction:
    cmp dword [r12], 0x20766F6D
    je .assemble_mov
    cmp dword [r12], 0x20646461
    je .assemble_add
    cmp dword [r12], 0x20627573
    je .assemble_sub
    cmp dword [r12], 0x20636E69
    je .assemble_inc
    cmp dword [r12], 0x20636564
    je .assemble_dec
    cmp dword [r12], 0x20726F78
    je .assemble_xor
    cmp word [r12], 0x6F6E
    jne .check_hlt
    cmp byte [r12 + 2], 'p'
    je .assemble_nop
.check_hlt:
    cmp word [r12], 0x6C68
    jne .check_ret
    cmp byte [r12 + 2], 't'
    je .assemble_hlt
.check_ret:
    cmp word [r12], 0x6572
    jne .compile_error
    cmp byte [r12 + 2], 't'
    je .assemble_ret
    jmp .compile_error

.skip_directive:
    ; Ignore the rest of a directive/label line.
    mov al, [r12]
    test al, al
    jz .source_complete
    inc r12
    cmp al, 10
    jne .skip_directive
    jmp .source_next

.assemble_mov:
    lea rdi, [r12 + 4]
    call nasm_parse_register
    cmp eax, -1
    je .compile_error
    mov r15d, eax              ; x86 opcode register number
    mov rdi, rdx
    call nasm_skip_spaces
    cmp byte [rax], ','
    jne .compile_error
    lea rdi, [rax + 1]
    call nasm_parse_number
    jc .compile_error
    mov r13, rax               ; immediate
    mov rdi, rdx
    call nasm_check_line_end
    test eax, eax
    jz .compile_error
    cmp r14d, 4086
    ja .compile_error
    mov byte [nasm_binary + r14], 0x48
    mov byte [nasm_binary + r14 + 1], 0xB8
    add r15b, 0
    mov al, r15b
    add al, 0xB8
    mov [nasm_binary + r14 + 1], al
    mov [nasm_binary + r14 + 2], r13
    add r14d, 10
    jmp .advance_line

.assemble_add:
.assemble_sub:
    mov r15d, 0
    cmp byte [r12], 'a'
    jne .sub_instruction
    mov r15d, 0xC0             ; ADD RAX, imm
    jmp .parse_rax_imm
.sub_instruction:
    mov r15d, 0xE8             ; SUB RAX, imm
.parse_rax_imm:
    lea rdi, [r12 + 4]
    cmp dword [rdi], 0x2C786172
    jne .compile_error
    lea rdi, [rdi + 4]
    call nasm_parse_number
    jc .compile_error
    mov r13, rax
    mov rdi, rdx
    call nasm_check_line_end
    test eax, eax
    jz .compile_error
    cmp r14d, 4088
    ja .compile_error
    ; Use 83 /0 or /5 imm8 where possible, otherwise 05/2D imm32.
    cmp r13, 127
    ja .wide_arithmetic
    mov byte [nasm_binary + r14], 0x48
    mov byte [nasm_binary + r14 + 1], 0x83
    mov al, r15b
    mov [nasm_binary + r14 + 2], al
    mov [nasm_binary + r14 + 3], r13b
    add r14d, 4
    jmp .advance_line
.wide_arithmetic:
    cmp r13, 0x7FFFFFFF
    ja .compile_error
    mov byte [nasm_binary + r14], 0x48
    cmp r15b, 0xC0
    jne .wide_sub
    mov byte [nasm_binary + r14 + 1], 0x05
    jmp .wide_imm
.wide_sub:
    mov byte [nasm_binary + r14 + 1], 0x2D
.wide_imm:
    mov dword [nasm_binary + r14 + 2], r13d
    add r14d, 6
    jmp .advance_line

.assemble_inc:
    cmp word [r12 + 4], 0x6172
    jne .compile_error
    cmp byte [r12 + 6], 'x'
    jne .compile_error
    lea rdi, [r12 + 7]
    call nasm_check_line_end
    test eax, eax
    jz .compile_error
    cmp r14d, 4094
    ja .compile_error
    mov word [nasm_binary + r14], 0xFF48
    mov byte [nasm_binary + r14 + 2], 0xC0
    add r14d, 3
    jmp .advance_line

.assemble_dec:
    cmp word [r12 + 4], 0x6172
    jne .compile_error
    cmp byte [r12 + 6], 'x'
    jne .compile_error
    lea rdi, [r12 + 7]
    call nasm_check_line_end
    test eax, eax
    jz .compile_error
    cmp r14d, 4094
    ja .compile_error
    mov word [nasm_binary + r14], 0xFF48
    mov byte [nasm_binary + r14 + 2], 0xC8
    add r14d, 3
    jmp .advance_line

.assemble_xor:
    cmp dword [r12 + 4], 0x2C786172
    jne .compile_error
    cmp word [r12 + 9], 0x6172
    jne .compile_error
    cmp byte [r12 + 11], 'x'
    jne .compile_error
    lea rdi, [r12 + 12]
    call nasm_check_line_end
    test eax, eax
    jz .compile_error
    cmp r14d, 4093
    ja .compile_error
    mov dword [nasm_binary + r14], 0xC03148
    add r14d, 3
    jmp .advance_line

.assemble_nop:
    cmp byte [r12 + 3], 10
    je .emit_nop
    cmp byte [r12 + 3], ';'
    je .emit_nop
    cmp byte [r12 + 3], 0
    jne .compile_error
.emit_nop:
    cmp r14d, 4095
    ja .compile_error
    mov byte [nasm_binary + r14], 0x90
    inc r14d
    jmp .advance_line

.assemble_hlt:
    cmp byte [r12 + 3], 10
    je .emit_hlt
    cmp byte [r12 + 3], ';'
    je .emit_hlt
    cmp byte [r12 + 3], 0
    jne .compile_error
.emit_hlt:
    cmp r14d, 4095
    ja .compile_error
    mov byte [nasm_binary + r14], 0xF4
    inc r14d
    jmp .advance_line

.assemble_ret:
    cmp byte [r12 + 3], 10
    je .emit_ret
    cmp byte [r12 + 3], ';'
    je .emit_ret
    cmp byte [r12 + 3], 0
    jne .compile_error
.emit_ret:
    cmp r14d, 4095
    ja .compile_error
    mov byte [nasm_binary + r14], 0xC3
    inc r14d
    jmp .advance_line

.advance_line:
    mov al, [r12]
    test al, al
    jz .source_complete
    inc r12
    cmp al, 10
    jne .advance_line
    jmp .source_next

.source_complete:
    test r14d, r14d
    jz .compile_error
    lea rdi, [msg_assembled]
    call screen_print
    mov rax, r14
    call screen_print_hex64
    lea rdi, [msg_bytes]
    call screen_print
    call nasm_vm_execute
    jmp .run_done

.compile_error:
    lea rdi, [msg_compile_error]
    call screen_print
    mov eax, -1
    jmp .run_done

.run_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

nasm_vm_selftest:
    sub rsp, 8
    lea rdi, [nasm_selftest_source]
    call nasm_compile_run
    add rsp, 8
    ret

; RDI=pointer to register token; returns EAX opcode register id and RDX=next.
; IDs match MOV r64,imm64 opcode B8+rd.
nasm_parse_register:
    cmp dword [rdi], 0x2C786172
    je .reg_rax
    cmp dword [rdi], 0x2C786272
    je .reg_rbx
    cmp dword [rdi], 0x2C786372
    je .reg_rcx
    cmp dword [rdi], 0x2C786472
    je .reg_rdx
    mov eax, -1
    ret
.reg_rax:
    xor eax, eax
    jmp .reg_done
.reg_rbx:
    mov eax, 3
    jmp .reg_done
.reg_rcx:
    mov eax, 1
    jmp .reg_done
.reg_rdx:
    mov eax, 2
.reg_done:
    lea rdx, [rdi + 3]
    ret

; RDI=pointer; returns RAX=value, RDX=first char after number, CF=error.
; Decimal and 0x hexadecimal are accepted.
nasm_parse_number:
    mov rsi, rdi
    call nasm_skip_spaces
    mov rsi, rax
    mov r8d, 10
    xor r9d, r9d               ; sign flag
    cmp byte [rsi], '-'
    jne .number_prefix
    mov r9d, 1
    inc rsi
.number_prefix:
    cmp byte [rsi], '0'
    jne .number_begin
    cmp byte [rsi + 1], 'x'
    jne .number_begin
    mov r8d, 16
    add rsi, 2
.number_begin:
    xor eax, eax
    xor r10d, r10d
.number_loop:
    movzx ecx, byte [rsi]
    cmp cl, '0'
    jb .number_done
    cmp cl, '9'
    jbe .number_digit
    cmp r8d, 16
    jne .number_done
    cmp cl, 'A'
    jb .number_lower
    cmp cl, 'F'
    jbe .number_upper_digit
.number_lower:
    cmp cl, 'a'
    jb .number_done
    cmp cl, 'f'
    ja .number_done
    sub ecx, 'a' - 10
    jmp .number_accumulate
.number_upper_digit:
    sub ecx, 'A' - 10
    jmp .number_accumulate
.number_digit:
    sub ecx, '0'
.number_accumulate:
    imul rax, r8
    add rax, rcx
    inc rsi
    inc r10d
    jmp .number_loop
.number_done:
    test r10d, r10d
    jz .number_error
    test r9d, r9d
    jz .number_ok
    neg rax
.number_ok:
    mov rdx, rsi
    clc
    ret
.number_error:
    stc
    ret

; RDI=pointer; returns RAX=first non-space char pointer.
nasm_skip_spaces:
    mov rax, rdi
.skip:
    cmp byte [rax], ' '
    je .one
    cmp byte [rax], 9
    jne .done
.one:
    inc rax
    jmp .skip
.done:
    ret

; RDI=pointer after operand; accepts spaces, semicolon-comment, CR/LF or NUL.
nasm_check_line_end:
    mov rax, rdi
.check:
    cmp byte [rax], ' '
    je .more
    cmp byte [rax], 9
    je .more
    cmp byte [rax], ';'
    je .valid
    cmp byte [rax], 10
    je .valid
    cmp byte [rax], 13
    je .valid
    cmp byte [rax], 0
    je .valid
    xor eax, eax
    ret
.more:
    inc rax
    jmp .check
.valid:
    mov eax, 1
    ret

; Safe virtual execution of the emitted x86-64 instruction subset.
nasm_vm_execute:
    xor r15d, r15d
.vm_next:
    cmp r15d, r14d
    jae .vm_complete
    movzx eax, byte [nasm_binary + r15]
    cmp al, 0x48
    je .vm_rex
    cmp al, 0x90
    je .vm_nop
    cmp al, 0xF4
    je .vm_stop
    cmp al, 0xC3
    je .vm_stop
    jmp .vm_error

.vm_rex:
    movzx eax, byte [nasm_binary + r15 + 1]
    cmp al, 0xB8
    jb .vm_group
    cmp al, 0xBB
    jbe .vm_mov_imm64
.vm_group:
    cmp al, 0x83
    je .vm_imm8
    cmp al, 0x05
    je .vm_add_imm32
    cmp al, 0x2D
    je .vm_sub_imm32
    cmp al, 0xFF
    je .vm_incdec
    cmp al, 0x31
    je .vm_xor
    jmp .vm_error

.vm_mov_imm64:
    mov rax, [nasm_binary + r15 + 2]
    cmp byte [nasm_binary + r15 + 1], 0xB8
    je .vm_mov_rax
    cmp byte [nasm_binary + r15 + 1], 0xB9
    je .vm_mov_rcx
    cmp byte [nasm_binary + r15 + 1], 0xBA
    je .vm_mov_rdx
    mov [vm_rbx], rax
    jmp .vm_mov_done
.vm_mov_rax:
    mov [vm_rax], rax
    jmp .vm_mov_done
.vm_mov_rcx:
    mov [vm_rcx], rax
    jmp .vm_mov_done
.vm_mov_rdx:
    mov [vm_rdx], rax
.vm_mov_done:
    add r15d, 10
    jmp .vm_next

.vm_imm8:
    mov dl, [nasm_binary + r15 + 2]
    movzx eax, byte [nasm_binary + r15 + 3]
    cmp dl, 0xC0
    je .vm_add_imm8
    cmp dl, 0xE8
    je .vm_sub_imm8
    jmp .vm_error
.vm_add_imm8:
    add [vm_rax], rax
    add r15d, 4
    jmp .vm_next
.vm_sub_imm8:
    sub [vm_rax], rax
    add r15d, 4
    jmp .vm_next

.vm_add_imm32:
    mov eax, [nasm_binary + r15 + 2]
    add [vm_rax], rax
    add r15d, 6
    jmp .vm_next
.vm_sub_imm32:
    mov eax, [nasm_binary + r15 + 2]
    sub [vm_rax], rax
    add r15d, 6
    jmp .vm_next

.vm_incdec:
    mov dl, [nasm_binary + r15 + 2]
    cmp dl, 0xC0
    je .vm_inc
    cmp dl, 0xC8
    je .vm_dec
    jmp .vm_error
.vm_inc:
    inc qword [vm_rax]
    add r15d, 3
    jmp .vm_next
.vm_dec:
    dec qword [vm_rax]
    add r15d, 3
    jmp .vm_next

.vm_xor:
    cmp byte [nasm_binary + r15 + 2], 0xC0
    jne .vm_error
    mov qword [vm_rax], 0
    add r15d, 3
    jmp .vm_next

.vm_nop:
    inc r15d
    jmp .vm_next
.vm_stop:
    mov r15d, r14d
.vm_complete:
    lea rdi, [msg_result]
    call screen_print
    mov rax, [vm_rax]
    call screen_print_hex64
    mov al, 10
    call screen_putc
    xor eax, eax
    ret
.vm_error:
    lea rdi, [msg_runtime_error]
    call screen_print
    mov eax, -1
    ret

section .rodata
msg_assembled: db 'ASMP NASM-subset: assembled ',0
msg_bytes: db ' bytes. Running in safe x86-64 VM.',10,0
msg_compile_error: db 'NASM subset: unsupported syntax or invalid operand.',10,0
msg_runtime_error: db 'NASM VM: invalid opcode in assembled buffer.',10,0
msg_result: db 'RAX = ',0
nasm_selftest_source:
    db 'BITS 64',10
    db 'section .text',10
    db 'global _start',10
    db '_start:',10
    db '    mov rax, 0x61',10
    db '    add rax, 1',10
    db '    ret',10,0

section .bss
alignb 16
nasm_source_buffer: resb 4097
nasm_binary: resb 4096
vm_rax: resq 1
vm_rbx: resq 1
vm_rcx: resq 1
vm_rdx: resq 1
