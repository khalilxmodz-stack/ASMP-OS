BITS 64
default rel
extern pmm_alloc_page

section .text
 global usb_ohci_init

; Initialize OHCI operational registers and allocate its HCCA.
; Input: RDI = MMIO BAR0 (must be identity-mapped in the first GiB).
; Returns EAX=0 on success, -1 on failure.
usb_ohci_init:
    push r12
    push r13
    sub rsp, 8
    mov r12, rdi
    test r12, r12
    jz .failed
    cmp r12, 0x40000000
    jae .failed
    test r12, 0xFFF
    jnz .failed

    ; Disable all OHCI interrupts and request a host-controller reset.
    mov dword [r12 + 0x14], 0xFFFFFFFF
    mov dword [r12 + 0x08], 0x00000001
    mov ecx, 0x100000
.reset_wait:
    mov eax, [r12 + 0x08]
    test eax, 1
    jz .reset_done
    pause
    loop .reset_wait
    jmp .failed

.reset_done:
    call pmm_alloc_page
    test rax, rax
    jz .failed
    mov r13, rax

    ; HCCA is 256-byte aligned; the page allocator returns 4 KiB alignment.
    mov dword [r12 + 0x18], r13d
    mov dword [r12 + 0x34], 0x00002EDF
    mov dword [r12 + 0x40], 0x00002A2F
    mov dword [r12 + 0x0C], 0xFFFFFFFF

    ; Select Operational state (HCFS=10b); keep list processing disabled.
    mov eax, [r12 + 0x04]
    and eax, 0xFFFFFF3F
    or eax, 0x00000080
    mov [r12 + 0x04], eax

    xor eax, eax
    jmp .done
.failed:
    mov eax, -1
.done:
    add rsp, 8
    pop r13
    pop r12
    ret
