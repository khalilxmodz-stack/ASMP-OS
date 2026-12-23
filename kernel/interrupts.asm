BITS 64
default rel
section .text
 global interrupts_init
 extern keyboard_irq_push

interrupts_init:
    sub rsp, 8
    lea rdi, [idt_table]
    xor eax, eax
    mov ecx, 512
    cld
    rep stosq
    mov edi, 0x21
    lea rsi, [irq1_stub]
    call idt_set_gate
    lidt [idtr]

    mov al, 0x11
    out 0x20, al
    out 0xA0, al
    mov al, 0x20
    out 0x21, al
    mov al, 0x28
    out 0xA1, al
    mov al, 0x04
    out 0x21, al
    mov al, 0x02
    out 0xA1, al
    mov al, 0x01
    out 0x21, al
    out 0xA1, al
    mov al, 0xFD
    out 0x21, al
    mov al, 0xFF
    out 0xA1, al
    add rsp, 8
    ret

idt_set_gate:
    push rax
    push rbx
    mov rax, rdi
    shl rax, 4
    lea rbx, [idt_table]
    add rbx, rax
    mov word [rbx], si
    mov word [rbx + 2], 0x08
    mov byte [rbx + 4], 0
    mov byte [rbx + 5], 0x8E
    shr rsi, 16
    mov word [rbx + 6], si
    shr rsi, 16
    mov dword [rbx + 8], esi
    mov dword [rbx + 12], 0
    pop rbx
    pop rax
    ret

irq1_stub:
    cld
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15
    call keyboard_irq_push
    mov al, 0x20
    out 0x20, al
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    iretq

section .data
align 16
idtr:
    dw 4095
    dq idt_table
section .bss
align 16
idt_table: resb 4096
