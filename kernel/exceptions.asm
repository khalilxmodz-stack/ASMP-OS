BITS 64
default rel

extern screen_print, screen_print_hex64

section .text

%macro EXCEPTION_NO_ERROR 1
 global isr%1
isr%1:
    push byte 0
    push byte %1
    jmp exception_common
%endmacro

%macro EXCEPTION_ERROR 1
 global isr%1
isr%1:
    push byte %1
    jmp exception_common
%endmacro

EXCEPTION_NO_ERROR 0
EXCEPTION_NO_ERROR 1
EXCEPTION_NO_ERROR 2
EXCEPTION_NO_ERROR 3
EXCEPTION_NO_ERROR 4
EXCEPTION_NO_ERROR 5
EXCEPTION_NO_ERROR 6
EXCEPTION_NO_ERROR 7
EXCEPTION_ERROR    8
EXCEPTION_NO_ERROR 9
EXCEPTION_ERROR   10
EXCEPTION_ERROR   11
EXCEPTION_ERROR   12
EXCEPTION_ERROR   13
EXCEPTION_ERROR   14
EXCEPTION_NO_ERROR 15
EXCEPTION_NO_ERROR 16
EXCEPTION_ERROR   17
EXCEPTION_NO_ERROR 18
EXCEPTION_NO_ERROR 19
EXCEPTION_NO_ERROR 20
EXCEPTION_ERROR   21
EXCEPTION_NO_ERROR 22
EXCEPTION_NO_ERROR 23
EXCEPTION_NO_ERROR 24
EXCEPTION_NO_ERROR 25
EXCEPTION_NO_ERROR 26
EXCEPTION_NO_ERROR 27
EXCEPTION_NO_ERROR 28
EXCEPTION_ERROR   29
EXCEPTION_ERROR   30
EXCEPTION_NO_ERROR 31

; After saving registers:
; [rsp+120]=vector, [rsp+128]=error, [rsp+136]=RIP.
exception_common:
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
    mov rdi, rsp
    and rsp, -16
    call exception_dispatch
    mov rsp, r12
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
    add rsp, 16
    iretq

exception_dispatch:
    cli
    push rbx
    mov rbx, rdi
    lea rdi, [msg_exception]
    call screen_print

    mov eax, [rbx + 120]
    lea rdx, [exception_names]
    mov rdi, [rdx + rax * 8]
    call screen_print

    ; Extra context for the two most important kernel-protection faults.
    mov eax, [rbx + 120]
    cmp eax, 8
    jne .check_gp
    lea rdi, [msg_double_fault]
    call screen_print
    jmp .print_error
.check_gp:
    cmp eax, 13
    jne .print_error
    lea rdi, [msg_general_protection]
    call screen_print

.print_error:
    lea rdi, [msg_error]
    call screen_print
    mov rax, [rbx + 128]
    call screen_print_hex64

    lea rdi, [msg_rip]
    call screen_print
    mov rax, [rbx + 136]
    call screen_print_hex64

    ; CR2 is defined for #PF and contains the faulting linear address.
    cmp dword [rbx + 120], 14
    jne .halt_message
    lea rdi, [msg_cr2]
    call screen_print
    mov rax, cr2
    call screen_print_hex64

.halt_message:
    lea rdi, [msg_halted]
    call screen_print
.halt_forever:
    cli
    hlt
    jmp .halt_forever

section .rodata
msg_exception: db 10,'ASMP-OS FATAL CPU EXCEPTION: ',0
msg_double_fault: db 10,'Double Fault: dedicated IST1 stack was used.',0
msg_general_protection: db 10,'General Protection Fault: dedicated IST2 stack was used.',0
msg_error:     db 10,'Error code: ',0
msg_rip:       db 10,'Instruction pointer: ',0
msg_cr2:       db 10,'Page-fault linear address (CR2): ',0
msg_halted:    db 10,'Kernel halted to prevent further damage.',10,0

exception_names:
    dq exc0, exc1, exc2, exc3, exc4, exc5, exc6, exc7
    dq exc8, exc9, exc10, exc11, exc12, exc13, exc14, exc15
    dq exc16, exc17, exc18, exc19, exc20, exc21, exc22, exc23
    dq exc24, exc25, exc26, exc27, exc28, exc29, exc30, exc31

exc0:  db '#DE Divide Error',0
exc1:  db '#DB Debug',0
exc2:  db 'NMI',0
exc3:  db '#BP Breakpoint',0
exc4:  db '#OF Overflow',0
exc5:  db '#BR Bound Range',0
exc6:  db '#UD Invalid Opcode',0
exc7:  db '#NM Device Not Available',0
exc8:  db '#DF Double Fault',0
exc9:  db 'Coprocessor Segment Overrun',0
exc10: db '#TS Invalid TSS',0
exc11: db '#NP Segment Not Present',0
exc12: db '#SS Stack Segment Fault',0
exc13: db '#GP General Protection',0
exc14: db '#PF Page Fault',0
exc15: db 'Reserved Exception 15',0
exc16: db '#MF x87 Floating Point',0
exc17: db '#AC Alignment Check',0
exc18: db '#MC Machine Check',0
exc19: db '#XM SIMD Floating Point',0
exc20: db '#VE Virtualization',0
exc21: db '#CP Control Protection',0
exc22: db 'Reserved Exception 22',0
exc23: db 'Reserved Exception 23',0
exc24: db 'Reserved Exception 24',0
exc25: db 'Reserved Exception 25',0
exc26: db 'Reserved Exception 26',0
exc27: db 'Reserved Exception 27',0
exc28: db '#HV Hypervisor Injection',0
exc29: db '#VC VMM Communication',0
exc30: db '#SX Security Exception',0
exc31: db 'Reserved Exception 31',0
