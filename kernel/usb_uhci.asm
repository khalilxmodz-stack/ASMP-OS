BITS 64
default rel
extern pmm_alloc_page

section .text
 global usb_uhci_init

; Initialize a UHCI controller's frame-list engine.
; Input: RDI = I/O BAR base. Returns EAX=0 on success, -1 on failure.
usb_uhci_init:
    push r12
    push r13
    sub rsp, 8
    mov r12d, edi
    and r12d, 0xFFFC
    test r12d, r12d
    jz .failed
    cmp r12d, 0xFFE4
    ja .failed

    ; Stop the controller, then issue Host Controller Reset.
    mov dx, r12w
    xor eax, eax
    out dx, ax
    mov ax, 0x0002
    out dx, ax
    mov ecx, 0x10000
.reset_wait:
    in ax, dx
    test ax, 0x0002
    jz .reset_done
    pause
    loop .reset_wait
    jmp .failed

.reset_done:
    call pmm_alloc_page
    test rax, rax
    jz .failed
    mov r13, rax

    ; A terminated frame list is a valid idle schedule.
    mov rdi, r13
    mov eax, 1
    mov ecx, 1024
    cld
    rep stosd

    ; USBINTR = 0, FRNUM = 0, FLBASEADD = DMA page, SOFMOD = 64.
    mov dx, r12w
    add dx, 0x04
    xor eax, eax
    out dx, ax
    add dx, 0x02
    xor eax, eax
    out dx, ax
    add dx, 0x02
    mov eax, r13d
    out dx, eax
    add dx, 0x04
    mov al, 0x40
    out dx, al

    ; Clear pending status, enable Configure Flag/64-byte packets, run.
    mov dx, r12w
    add dx, 0x02
    mov ax, 0x003F
    out dx, ax
    sub dx, 0x02
    mov ax, 0x00C1
    out dx, ax

    ; Wait for HCHalted to deassert.
    mov ecx, 0x10000
.run_wait:
    mov dx, r12w
    add dx, 0x02
    in ax, dx
    test ax, 0x0020
    jz .success
    pause
    loop .run_wait
    jmp .failed

.success:
    xor eax, eax
    jmp .done
.failed:
    mov eax, -1
.done:
    add rsp, 8
    pop r13
    pop r12
    ret
