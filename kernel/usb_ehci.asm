BITS 64
default rel
extern pmm_alloc_page

section .text
 global usb_ehci_init

; Initialize EHCI capability/operational registers and a terminated periodic list.
; Input: RDI = MMIO BAR0. Returns EAX=0 on success, -1 on failure.
usb_ehci_init:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
    test r12, r12
    jz .failed
    cmp r12, 0x40000000
    jae .failed
    test r12, 0x0F
    jnz .failed

    ; CAPLENGTH gives the offset of the operational register block.
    movzx eax, byte [r12]
    cmp eax, 0x10
    jb .failed
    cmp eax, 0x40
    ja .failed
    lea r14, [r12 + rax]

    ; Stop and reset the host controller.
    mov eax, [r14 + 0x00]
    and eax, 0xFFFFFFFE
    mov [r14 + 0x00], eax
    or eax, 0x00000002
    mov [r14 + 0x00], eax
    mov ecx, 0x100000
.reset_wait:
    mov eax, [r14 + 0x00]
    test eax, 0x00000002
    jz .reset_done
    pause
    loop .reset_wait
    jmp .failed

.reset_done:
    ; Allocate a 4 KiB periodic frame list; all 1024 entries terminate.
    call pmm_alloc_page
    test rax, rax
    jz .failed
    mov r13, rax
    mov rdi, r13
    mov eax, 1
    mov ecx, 1024
    cld
    rep stosd

    ; Keep all DMA addresses below 4 GiB (allocator currently does so).
    mov dword [r14 + 0x10], 0
    mov dword [r14 + 0x14], r13d
    mov dword [r14 + 0x18], 0
    mov dword [r14 + 0x08], 0
    mov dword [r14 + 0x04], 0x3F

    ; Hand routing to EHCI and put the controller into Run state.
    mov dword [r14 + 0x40], 1
    mov dword [r14 + 0x00], 1

    ; Read the root-port count from HCSPARAMS.
    mov eax, [r12 + 0x04]
    and eax, 0x0F
    mov [ehci_port_count], eax
    xor eax, eax
    jmp .done
.failed:
    mov eax, -1
.done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

section .bss
align 4
ehci_port_count: resd 1
