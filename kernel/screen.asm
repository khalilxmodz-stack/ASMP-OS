BITS 64
default rel
section .text
 global screen_clear
 global screen_putc
 global screen_print
 global screen_print_hex64

screen_clear:
    push rdi
    push rcx
    push rax
    mov rdi, 0xB8000
    mov ax, 0x0F20
    mov ecx, 2000
    cld
    rep stosw
    mov byte [screen_row], 0
    mov byte [screen_col], 0
    pop rax
    pop rcx
    pop rdi
    ret

screen_putc:
    push rbx
    push rcx
    push rdx
%ifdef ASMP_DEBUGCON
    mov dx, 0x00E9
    out dx, al
%endif
    cmp al, 10
    je .newline
    cmp al, 13
    je .carriage
    cmp al, 8
    je .backspace
    mov ah, 0x0F
    movzx edx, byte [screen_row]
    imul edx, 80
    movzx ecx, byte [screen_col]
    add edx, ecx
    mov ebx, 0xB8000
    mov [rbx + rdx * 2], ax
    inc byte [screen_col]
    cmp byte [screen_col], 80
    jb .done
.newline:
    mov byte [screen_col], 0
    inc byte [screen_row]
    cmp byte [screen_row], 25
    jb .done
    call screen_scroll
    jmp .done
.carriage:
    mov byte [screen_col], 0
    jmp .done
.backspace:
    cmp byte [screen_col], 0
    je .done
    dec byte [screen_col]
    movzx edx, byte [screen_row]
    imul edx, 80
    movzx ecx, byte [screen_col]
    add edx, ecx
    mov ebx, 0xB8000
    mov word [rbx + rdx * 2], 0x0F20
.done:
    pop rdx
    pop rcx
    pop rbx
    ret

screen_scroll:
    push rsi
    push rdi
    push rcx
    push rax
    mov rsi, 0xB8000 + 160
    mov rdi, 0xB8000
    mov ecx, 1920
    cld
    rep movsw
    mov rdi, 0xB8000 + 3840
    mov ax, 0x0F20
    mov ecx, 80
    rep stosw
    mov byte [screen_row], 24
    pop rax
    pop rcx
    pop rdi
    pop rsi
    ret

screen_print:
    push rbx
    mov rbx, rdi
.loop:
    mov al, [rbx]
    test al, al
    jz .done
    call screen_putc
    inc rbx
    jmp .loop
.done:
    pop rbx
    ret

screen_print_hex64:
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    mov rbx, rax
    lea rsi, [hex_digits]
    mov al, '0'
    call screen_putc
    mov al, 'x'
    call screen_putc
    mov ecx, 16
.loop:
    mov rdx, rbx
    shr rdx, 60
    mov al, [rsi + rdx]
    call screen_putc
    shl rbx, 4
    loop .loop
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

section .rodata
hex_digits: db '0123456789ABCDEF'
section .bss
screen_row: resb 1
screen_col: resb 1
