BITS 64
default rel

section .text
 global interrupts_init
 extern keyboard_irq_push
 extern process_int80_stub
 extern gdt64_tss_descriptor
 extern isr0, isr1, isr2, isr3, isr4, isr5, isr6, isr7
 extern isr8, isr9, isr10, isr11, isr12, isr13, isr14, isr15
 extern isr16, isr17, isr18, isr19, isr20, isr21, isr22, isr23
 extern isr24, isr25, isr26, isr27, isr28, isr29, isr30, isr31

interrupts_init:
    push rbx
    push r12
    sub rsp, 8

    call setup_tss

    lea rbx, [exception_stub_table]
    xor r12d, r12d
.install_exceptions:
    mov rdi, r12
    mov rsi, [rbx + r12 * 8]
    xor edx, edx
    cmp r12d, 8
    jne .check_gp_ist
    mov edx, 1                ; IST1: dedicated Double Fault stack
    jmp .install_gate
.check_gp_ist:
    cmp r12d, 13
    jne .check_pf_ist
    mov edx, 2                ; IST2: dedicated General Protection stack
    jmp .install_gate
.check_pf_ist:
    cmp r12d, 14
    jne .install_gate
    mov edx, 3                ; IST3: dedicated Page Fault stack
.install_gate:
    call idt_set_gate
    inc r12d
    cmp r12d, 32
    jb .install_exceptions

    mov edi, 0x21
    lea rsi, [irq1_stub]
    xor edx, edx
    call idt_set_gate

    ; Ring 3 may invoke the kernel system-call gate at vector 0x80.
    mov edi, 0x80
    lea rsi, [process_int80_stub]
    xor edx, edx
    call idt_set_gate
    mov byte [idt_table + 0x80 * 16 + 5], 0xEE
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

; Install a 64-bit available TSS descriptor in the bootstrap GDT, load it,
; and provide independent stacks for ring transitions and critical exceptions.
setup_tss:
    lea rdi, [tss64]
    xor eax, eax
    mov ecx, 104 / 8
    cld
    rep stosq

    lea rax, [privilege_stack_top]
    mov [tss64 + 4], rax         ; RSP0
    lea rax, [double_fault_stack_top]
    mov [tss64 + 36], rax        ; IST1
    lea rax, [general_protection_stack_top]
    mov [tss64 + 44], rax        ; IST2
    lea rax, [page_fault_stack_top]
    mov [tss64 + 52], rax        ; IST3
    mov word [tss64 + 102], 104  ; no I/O bitmap (base is beyond TSS limit)

    ; 16-byte 64-bit TSS descriptor: limit=103, type=available TSS (0x89).
    lea rax, [tss64]
    mov rdx, rax
    and rdx, 0xFFFFFF
    shl rdx, 16
    mov rcx, 0x0000890000000067
    or rdx, rcx
    mov rcx, rax
    shr rcx, 24
    and rcx, 0xFF
    shl rcx, 56
    or rdx, rcx
    mov [gdt64_tss_descriptor], rdx
    shr rax, 32
    mov [gdt64_tss_descriptor + 8], rax

    mov ax, 0x18
    ltr ax
    ret

; RDI=vector, RSI=handler address, RDX=IST index (0 means current stack).
idt_set_gate:
    push rax
    push rbx
    mov rax, rdi
    shl rax, 4
    lea rbx, [idt_table]
    add rbx, rax
    mov word [rbx], si
    mov word [rbx + 2], 0x08
    mov byte [rbx + 4], dl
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
alignb 16
idt_table: resb 4096
alignb 16
tss64: resb 104
alignb 16
privilege_stack: resb 16384
privilege_stack_top:
alignb 16
double_fault_stack: resb 16384
double_fault_stack_top:
alignb 16
general_protection_stack: resb 16384
general_protection_stack_top:
alignb 16
page_fault_stack: resb 16384
page_fault_stack_top:
