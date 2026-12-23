BITS 64
default rel

section .text
 global interrupts_init
 extern keyboard_irq_push
 extern isr0, isr1, isr2, isr3, isr4, isr5, isr6, isr7
 extern isr8, isr9, isr10, isr11, isr12, isr13, isr14, isr15
 extern isr16, isr17, isr18, isr19, isr20, isr21, isr22, isr23
 extern isr24, isr25, isr26, isr27, isr28, isr29, isr30, isr31

interrupts_init:
    push rbx
    push r12
    sub rsp, 8

    lea rbx, [exception_stub_table]
    xor r12d, r12d
.install_exceptions:
    mov rdi, r12
    mov rsi, [rbx + r12 * 8]
    call idt_set_gate
    inc r12d
    cmp r12d, 32
    jb .install_exceptions

    mov edi, 0x21
    lea rsi, [irq1_stub]
    call idt_set_gate
    lidt [idtr]

    ; Remap both 8259 PICs to vectors 0x20 and 0x28.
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

    ; Keep only keyboard IRQ1 unmasked on the master PIC.
    mov al, 0xFD
    out 0x21, al
    mov al, 0xFF
    out 0xA1, al

    add rsp, 8
    pop r12
    pop rbx
    ret

; Install one 16-byte interrupt gate. RDI=vector, RSI=handler address.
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

; IRQ1: preserve the full interrupted register set and align the call stack.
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
    mov r12, rsp
    and rsp, -16
    call keyboard_irq_push
    mov rsp, r12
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

section .rodata
align 8
exception_stub_table:
    dq isr0, isr1, isr2, isr3, isr4, isr5, isr6, isr7
    dq isr8, isr9, isr10, isr11, isr12, isr13, isr14, isr15
    dq isr16, isr17, isr18, isr19, isr20, isr21, isr22, isr23
    dq isr24, isr25, isr26, isr27, isr28, isr29, isr30, isr31

section .data
align 16
idtr:
    dw 4095
    dq idt_table

section .bss
align 16
idt_table: resb 4096
