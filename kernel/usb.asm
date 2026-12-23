BITS 64
default rel
section .text
 global usb_init
 global usb_report
 extern screen_print
 extern screen_print_hex64
 extern screen_putc

usb_init:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov qword [usb_uhci_count], 0
    mov qword [usb_ohci_count], 0
    mov qword [usb_ehci_count], 0
    mov qword [usb_xhci_count], 0
    xor r12d, r12d
.bus_loop:
    xor r13d, r13d
.device_loop:
    xor r14d, r14d
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    call usb_scan_function
    test eax, eax
    jz .next_device
    mov rdi, r12
    mov rsi, r13
    mov rdx, 0
    mov rcx, 0x0C
    call pci_read_dword
    shr eax, 16
    test al, 0x80
    jz .next_device
    mov r14d, 1
.function_loop:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    call usb_scan_function
    inc r14d
    cmp r14d, 8
    jb .function_loop
.next_device:
    inc r13d
    cmp r13d, 32
    jb .device_loop
    inc r12d
    cmp r12d, 256
    jb .bus_loop
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

usb_scan_function:
    push rbx
    mov rbx, rdx
    mov rcx, 0
    call pci_read_dword
    cmp ax, 0xFFFF
    je .absent
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbx
    mov rcx, 8
    call pci_read_dword
    mov ebx, eax
    shr ebx, 24
    cmp bl, 0x0C
    jne .present
    mov ebx, eax
    shr ebx, 16
    and ebx, 0xFF
    cmp bl, 0x03
    jne .present
    mov ebx, eax
    shr ebx, 8
    and ebx, 0xFF
    cmp bl, 0x00
    je .uhci
    cmp bl, 0x10
    je .ohci
    cmp bl, 0x20
    je .ehci
    cmp bl, 0x30
    je .xhci
    jmp .present
.uhci:
    inc qword [usb_uhci_count]
    jmp .present
.ohci:
    inc qword [usb_ohci_count]
    jmp .present
.ehci:
    inc qword [usb_ehci_count]
    jmp .present
.xhci:
    inc qword [usb_xhci_count]
.present:
    mov eax, 1
    pop rbx
    ret
.absent:
    xor eax, eax
    pop rbx
    ret

pci_read_dword:
    mov rax, rdi
    shl eax, 16
    mov r8, rsi
    shl r8d, 11
    or eax, r8d
    mov r8, rdx
    shl r8d, 8
    or eax, r8d
    or eax, 0x80000000
    mov r8d, ecx
    and r8d, 0xFC
    or eax, r8d
    mov dx, 0xCF8
    out dx, eax
    mov dx, 0xCFC
    in eax, dx
    ret

usb_report:
    sub rsp, 8
    lea rdi, [msg_usb_header]
    call screen_print
    lea rdi, [msg_uhci]
    call screen_print
    mov rax, [usb_uhci_count]
    call screen_print_hex64
    call print_newline
    lea rdi, [msg_ohci]
    call screen_print
    mov rax, [usb_ohci_count]
    call screen_print_hex64
    call print_newline
    lea rdi, [msg_ehci]
    call screen_print
    mov rax, [usb_ehci_count]
    call screen_print_hex64
    call print_newline
    lea rdi, [msg_xhci]
    call screen_print
    mov rax, [usb_xhci_count]
    call screen_print_hex64
    call print_newline
    lea rdi, [msg_usb_limit]
    call screen_print
    add rsp, 8
    ret

print_newline:
    sub rsp, 8
    mov al, 10
    call screen_putc
    add rsp, 8
    ret
section .rodata
msg_usb_header: db 'PCI USB host-controller scan:',10,0
msg_uhci: db '  USB 1.x UHCI: ',0
msg_ohci: db '  USB 1.x OHCI: ',0
msg_ehci: db '  USB 2.0 EHCI: ',0
msg_xhci: db '  xHCI: ',0
msg_usb_limit: db 'USB storage read/write is not enabled in this build.',10,0
section .bss
align 8
usb_uhci_count: resq 1
usb_ohci_count: resq 1
usb_ehci_count: resq 1
usb_xhci_count: resq 1
