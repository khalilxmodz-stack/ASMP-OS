BITS 64
default rel

section .text
 global usb_init
 global usb_report

 extern usb_uhci_init
 extern usb_ohci_init
 extern usb_ehci_init
 extern usb_ehci_enumerate
 extern screen_print
 extern screen_print_hex64
 extern screen_putc

usb_init:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov qword [usb_uhci_found], 0
    mov qword [usb_ohci_found], 0
    mov qword [usb_ehci_found], 0
    mov qword [usb_uhci_started], 0
    mov qword [usb_ohci_started], 0
    mov qword [usb_ehci_started], 0

    xor r12d, r12d
.bus_loop:
    xor r13d, r13d
.device_loop:
    xor r14d, r14d
.function_loop:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    xor ecx, ecx
    call pci_cfg_read32
    cmp ax, 0xFFFF
    je .function_missing

    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x08
    call pci_cfg_read32
    mov ebx, eax
    shr ebx, 24
    cmp bl, 0x0C
    jne .function_header
    mov ebx, eax
    shr ebx, 16
    and ebx, 0xFF
    cmp bl, 0x03
    jne .function_header
    mov ebx, eax
    shr ebx, 8
    and ebx, 0xFF
    mov r15d, ebx
    cmp r15d, 0x00
    je .found_uhci
    cmp r15d, 0x10
    je .found_ohci
    cmp r15d, 0x20
    je .found_ehci
    jmp .function_header

.found_uhci:
    inc qword [usb_uhci_found]
    call usb_start_controller
    jmp .function_header
.found_ohci:
    inc qword [usb_ohci_found]
    call usb_start_controller
    jmp .function_header
.found_ehci:
    inc qword [usb_ehci_found]
    call usb_start_controller

.function_header:
    test r14d, r14d
    jnz .next_function
    mov rdi, r12
    mov rsi, r13
    xor edx, edx
    mov ecx, 0x0C
    call pci_cfg_read32
    test eax, 0x00800000
    jnz .next_function
    jmp .next_device

.function_missing:
    test r14d, r14d
    jz .next_device
.next_function:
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

    ; Enumerate high-speed devices after controller discovery is complete.
    cmp qword [usb_ehci_started], 0
    je .no_ehci_enumeration
    call usb_ehci_enumerate
.no_ehci_enumeration:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

usb_start_controller:
    push rbx
    cmp r15d, 0x00
    je .start_uhci
    cmp r15d, 0x10
    je .start_ohci
    cmp r15d, 0x20
    je .start_ehci
    jmp .start_done

.start_uhci:
    call pci_enable_io_busmaster
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x20
    call pci_cfg_read32
    test eax, 1
    jz .start_done
    and eax, 0xFFFFFFFC
    test eax, eax
    jz .start_done
    mov rdi, rax
    call usb_uhci_init
    test eax, eax
    jnz .start_done
    inc qword [usb_uhci_started]
    jmp .start_done

.start_ohci:
    call pci_enable_mem_busmaster
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x10
    call pci_cfg_read32
    test eax, 1
    jnz .start_done
    mov ebx, eax
    and ebx, 0x0F
    cmp ebx, 0x04
    jne .ohci_bar_ready
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x14
    call pci_cfg_read32
    test eax, eax
    jnz .start_done
.ohci_bar_ready:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x10
    call pci_cfg_read32
    and eax, 0xFFFFFFF0
    test eax, eax
    jz .start_done
    mov rdi, rax
    call usb_ohci_init
    test eax, eax
    jnz .start_done
    inc qword [usb_ohci_started]
    jmp .start_done

.start_ehci:
    call pci_enable_mem_busmaster
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x10
    call pci_cfg_read32
    test eax, 1
    jnz .start_done
    mov ebx, eax
    and ebx, 0x0F
    cmp ebx, 0x04
    jne .ehci_bar_ready
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x14
    call pci_cfg_read32
    test eax, eax
    jnz .start_done
.ehci_bar_ready:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x10
    call pci_cfg_read32
    and eax, 0xFFFFFFF0
    test eax, eax
    jz .start_done
    mov rdi, rax
    call usb_ehci_init
    test eax, eax
    jnz .start_done
    inc qword [usb_ehci_started]

.start_done:
    pop rbx
    ret

pci_enable_io_busmaster:
    sub rsp, 8
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x04
    call pci_cfg_read32
    and eax, 0x0000FFFF
    or eax, 0x00000005
    mov r8d, eax
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x04
    call pci_cfg_write32
    add rsp, 8
    ret

pci_enable_mem_busmaster:
    sub rsp, 8
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x04
    call pci_cfg_read32
    and eax, 0x0000FFFF
    or eax, 0x00000006
    mov r8d, eax
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov ecx, 0x04
    call pci_cfg_write32
    add rsp, 8
    ret

pci_cfg_read32:
    mov eax, edi
    shl eax, 16
    mov r8d, esi
    shl r8d, 11
    or eax, r8d
    mov r8d, edx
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

pci_cfg_write32:
    mov r9d, r8d
    mov eax, edi
    shl eax, 16
    mov r8d, esi
    shl r8d, 11
    or eax, r8d
    mov r8d, edx
    shl r8d, 8
    or eax, r8d
    or eax, 0x80000000
    mov r8d, ecx
    and r8d, 0xFC
    or eax, r8d
    mov dx, 0xCF8
    out dx, eax
    mov dx, 0xCFC
    mov eax, r9d
    out dx, eax
    ret

usb_report:
    sub rsp, 8
    lea rdi, [msg_usb_title]
    call screen_print
    lea rdi, [msg_uhci]
    call screen_print
    mov rax, [usb_uhci_found]
    call screen_print_hex64
    lea rdi, [msg_started]
    call screen_print
    mov rax, [usb_uhci_started]
    call screen_print_hex64
    call print_newline

    lea rdi, [msg_ohci]
    call screen_print
    mov rax, [usb_ohci_found]
    call screen_print_hex64
    lea rdi, [msg_started]
    call screen_print
    mov rax, [usb_ohci_started]
    call screen_print_hex64
    call print_newline

    lea rdi, [msg_ehci]
    call screen_print
    mov rax, [usb_ehci_found]
    call screen_print_hex64
    lea rdi, [msg_started]
    call screen_print
    mov rax, [usb_ehci_started]
    call screen_print_hex64
    call print_newline

    lea rdi, [msg_usb_todo]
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
msg_usb_title: db 'USB host controllers (found / initialized):',10,0
msg_uhci: db '  UHCI USB 1.x: ',0
msg_ohci: db '  OHCI USB 1.x: ',0
msg_ehci: db '  EHCI USB 2.0: ',0
msg_started: db ' / ',0
msg_usb_todo:
    db 'EHCI high-speed root-port enumeration and BOT block-device path attempted.',10
    db 'UHCI/OHCI companion enumeration and USB recovery are still incomplete.',10,0

section .bss
align 8
usb_uhci_found:   resq 1
usb_ohci_found:   resq 1
usb_ehci_found:   resq 1
usb_uhci_started: resq 1
usb_ohci_started:resq 1
usb_ehci_started:resq 1
