BITS 64
default rel

extern pmm_alloc_page
extern msc_ehci_attach
extern screen_print
extern screen_print_hex64

section .text
 global usb_ehci_init
 global usb_ehci_control_transfer
 global usb_ehci_bulk_transfer
 global usb_ehci_enumerate
 global ehci_operational_base
 global ehci_port_count
 extern screen_print

; Initialize an EHCI controller and enable a one-QH asynchronous schedule.
; RDI = MMIO BAR0 physical/identity-mapped address.
usb_ehci_init:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
    test r12, r12
    jz .init_bad
    test r12, 0x0F
    jnz .init_bad

    movzx eax, byte [r12]          ; CAPLENGTH
    cmp eax, 0x10
    jb .init_bad
    cmp eax, 0x40
    ja .init_bad
    lea r14, [r12 + rax]
    mov [ehci_operational_base], r14
    mov dword [ehci_next_address], 1

    ; Legacy support capability pointer is in HCCPARAMS bits 8..15.
    mov eax, [r12 + 8]
    shr eax, 8
    and eax, 0xFF
    mov [ehci_legacy_cap_ptr], eax

    ; Stop and reset EHCI.
    mov eax, [r14]
    and eax, 0xFFFFFFFE
    mov [r14], eax
    or eax, 2
    mov [r14], eax
    mov ecx, 0x100000
.reset_wait:
    mov eax, [r14]
    test eax, 2
    jz .reset_done
    pause
    loop .reset_wait
    jmp .init_bad

.reset_done:
    ; Install an async head QH that points to itself.
    lea rax, [ehci_async_qh]
    mov edx, eax
    or edx, 2                    ; horizontal link type = QH
    mov [ehci_async_qh + 0], edx
    mov dword [ehci_async_qh + 4], 0x00008000 ; head-of-reclamation
    mov dword [ehci_async_qh + 8], 0x40000000 ; Mult=1
    mov dword [ehci_async_qh + 12], 0
    mov dword [ehci_async_qh + 16], 1
    mov dword [ehci_async_qh + 20], 1
    mov dword [ehci_async_qh + 24], 0
    mov dword [r14 + 0x18], eax  ; ASYNCLISTADDR

    ; Disable interrupts; enable all ports through CONFIGFLAG.
    mov dword [r14 + 0x08], 0
    mov dword [r14 + 0x40], 1
    mov eax, [r12 + 4]           ; HCSPARAMS
    and eax, 0x0F
    mov [ehci_port_count], eax

    ; Run + asynchronous schedule enable.
    mov dword [r14 + 4], 0x3F    ; clear pending status bits
    mov dword [r14 + 0], 0x21
    mov ecx, 0x100000
.schedule_wait:
    mov eax, [r14 + 4]
    test eax, 0x8000             ; Async Schedule Status
    jnz .init_ok
    pause
    loop .schedule_wait
    jmp .init_bad

.init_ok:
    xor eax, eax
    jmp .init_done
.init_bad:
    mov eax, -1
.init_done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Fill qTD buffer pointers.
; RDI=qTD, RSI=buffer, RDX=byte count. Supports up to 5 pages.
ehci_qtd_set_buffers:
    push rbx
    push r12
    cld
    mov rbx, rdi
    mov r12, rsi
    mov eax, esi
    mov [rbx + 12], eax
    and rsi, -4096
    add rsi, 4096
    mov ecx, 4
    lea rdi, [rbx + 16]
.fill_page:
    mov eax, esi
    stosd
    add rsi, 4096
    loop .fill_page
    pop r12
    pop rbx
    ret

; Pause the async schedule before changing the singleton queue head.
; Returns EAX=0 when USBSTS.AsyncScheduleStatus becomes zero.
ehci_async_pause:
    mov rax, [ehci_operational_base]
    test rax, rax
    jz .pause_bad
    mov ecx, [rax]
    and ecx, 0xFFFFFFDF
    mov [rax], ecx
    mov ecx, 0x200000
.pause_wait:
    mov edx, [rax + 4]
    test edx, 0x00008000
    jz .pause_ok
    pause
    loop .pause_wait
.pause_bad:
    mov eax, -1
    ret
.pause_ok:
    xor eax, eax
    ret

; Resume the async schedule and wait for USBSTS.AsyncScheduleStatus=1.
ehci_async_resume:
    mov rax, [ehci_operational_base]
    test rax, rax
    jz .resume_bad
    mov ecx, [rax]
    or ecx, 0x00000020
    mov [rax], ecx
    mov ecx, 0x200000
.resume_wait:
    mov edx, [rax + 4]
    test edx, 0x00008000
    jnz .resume_ok
    pause
    loop .resume_wait
.resume_bad:
    mov eax, -1
    ret
.resume_ok:
    xor eax, eax
    ret

; Poll the last qTD token in the shared transfer queue.
; RDI=qTD token address. Returns EAX=0 on success, -1 on timeout/error.
ehci_wait_qtd:
    mov ecx, 0x200000
.poll:
    mov eax, [rdi]
    test eax, 0x80               ; Active
    jz .completed
    pause
    loop .poll
    mov eax, -1
    ret
.completed:
    test eax, 0x7C               ; Halted / transaction errors / babble / data error
    jnz .failed
    xor eax, eax
    ret
.failed:
    mov eax, -1
    ret

; EHCI control transfer.
; RDI=USB address, RSI=speed (0 low,1 full,2 high), RDX=EP0 max packet,
; RCX=8-byte SETUP packet, R8=data buffer or 0, R9=data length (0..4096).
; Returns EAX=0 / -1. Shared singleton queue: not re-entrant.
usb_ehci_control_transfer:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12d, edi
    mov r13d, esi
    mov r14d, edx
    mov r15, r8
    mov ebx, r9d
    test rcx, rcx
    jz .control_bad
    cmp ebx, 4096
    ja .control_bad
    cmp r14d, 8
    jb .control_bad
    cmp r14d, 1024
    ja .control_bad

    ; Copy SETUP bytes into DMA-safe static storage.
    lea rdi, [ehci_setup_dma]
    mov rsi, rcx
    mov ecx, 8
    cld
    rep movsb

    ; Setup qTD.
    lea rdi, [ehci_td_setup]
    xor eax, eax
    mov ecx, 8
    rep stosd
    lea rax, [ehci_td_setup]
    lea rdx, [ehci_td_data]
    test ebx, ebx
    jnz .setup_has_data
    lea rdx, [ehci_td_status]
.setup_has_data:
    mov [ehci_td_setup + 0], edx
    mov dword [ehci_td_setup + 4], 1
    mov dword [ehci_td_setup + 8], 0x00080E80
    lea rdi, [ehci_td_setup]
    lea rsi, [ehci_setup_dma]
    mov edx, 8
    call ehci_qtd_set_buffers

    ; Optional data qTD. SETUP bmRequestType bit7 selects IN direction.
    test ebx, ebx
    jz .setup_only
    lea rdi, [ehci_td_data]
    xor eax, eax
    mov ecx, 8
    rep stosd
    lea rax, [ehci_td_status]
    mov [ehci_td_data + 0], eax
    mov [ehci_td_data + 4], eax
    movzx eax, byte [ehci_setup_dma]
    test eax, 0x80
    jz .control_data_out
    mov eax, 0x80000D80        ; ACTIVE | CERR=3 | PID=IN | DATA1
    jmp .control_data_token
.control_data_out:
    mov eax, 0x80000C80        ; ACTIVE | CERR=3 | PID=OUT | DATA1
.control_data_token:
    mov edx, ebx
    shl edx, 16
    or eax, edx
    mov [ehci_td_data + 8], eax
    lea rdi, [ehci_td_data]
    mov rsi, r15
    mov edx, ebx
    call ehci_qtd_set_buffers
.setup_only:

    ; Status stage is always DATA1 and opposite to the data stage.
    lea rdi, [ehci_td_status]
    xor eax, eax
    mov ecx, 8
    rep stosd
    mov dword [ehci_td_status + 0], 1
    mov dword [ehci_td_status + 4], 1
    mov eax, 0x80008D80         ; default: IN status stage
    test ebx, ebx
    jz .status_ready
    test byte [ehci_setup_dma], 0x80
    jnz .status_out
    jmp .status_ready
.status_out:
    mov eax, 0x80008C80
.status_ready:
    mov [ehci_td_status + 8], eax

    ; Stop the schedule before modifying the live singleton QH.
    call ehci_async_pause
    test eax, eax
    jnz .control_bad

    ; Program QH endpoint characteristics and overlay.
    lea rax, [ehci_async_qh]
    mov edx, eax
    or edx, 2
    mov [ehci_async_qh + 0], edx
    mov eax, r12d
    and eax, 0x7F
    mov edx, r13d
    and edx, 3
    shl edx, 12
    or eax, edx
    or eax, 0x00004000         ; data toggle control (qTD owns toggles)
    mov edx, r14d
    shl edx, 16
    or eax, edx
    cmp r13d, 2
    je .control_epchar_ready
    or eax, 0x08000000         ; control endpoint flag for FS/LS
.control_epchar_ready:
    or eax, 0x00008000         ; head-of-reclamation QH
    mov [ehci_async_qh + 4], eax
    mov dword [ehci_async_qh + 8], 0x40000000
    lea eax, [ehci_td_setup]
    mov [ehci_async_qh + 16], eax
    mov dword [ehci_async_qh + 20], 1
    mov dword [ehci_async_qh + 24], 0
    mov dword [ehci_async_qh + 28], 0

    call ehci_async_resume
    test eax, eax
    jnz .control_bad

    ; Wait for the status stage to complete.
    lea rdi, [ehci_td_status + 8]
    call ehci_wait_qtd
    jmp .control_done
.control_bad:
    mov eax, -1
.control_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; EHCI bulk transfer.
; RDI=USB address, RSI=endpoint address, RDX=max packet, RCX=buffer,
; R8=length (1..16384), R9=initial DATA toggle (0/1).
; Returns EAX=0/-1, EDX=next toggle read from QH overlay.
usb_ehci_bulk_transfer:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12d, edi
    mov r13d, esi
    mov r14d, edx
    mov r15, rcx
    mov ebx, r8d
    test r15, r15
    jz .bulk_bad
    test ebx, ebx
    jz .bulk_bad
    cmp ebx, 16384
    ja .bulk_bad
    test r14d, r14d
    jz .bulk_bad
    cmp r14d, 0x07FF
    ja .bulk_bad

    lea rdi, [ehci_td_bulk]
    xor eax, eax
    mov ecx, 8
    rep stosd
    mov dword [ehci_td_bulk + 0], 1
    mov dword [ehci_td_bulk + 4], 1
    mov eax, 0x00000C80
    test r13b, 0x80
    jz .bulk_pid_ready
    or eax, 0x100
.bulk_pid_ready:
    test r9b, 1
    jz .bulk_toggle_ready
    or eax, 0x80000000
.bulk_toggle_ready:
    mov edx, ebx
    shl edx, 16
    or eax, edx
    mov [ehci_td_bulk + 8], eax
    lea rdi, [ehci_td_bulk]
    mov rsi, r15
    mov edx, ebx
    call ehci_qtd_set_buffers

    ; Stop the schedule before modifying the live singleton QH.
    call ehci_async_pause
    test eax, eax
    jnz .bulk_bad

    ; Bulk endpoint QH, high-speed direct root-port device.
    lea rax, [ehci_async_qh]
    mov edx, eax
    or edx, 2
    mov [ehci_async_qh + 0], edx
    mov eax, r12d
    and eax, 0x7F
    mov edx, r13d
    and edx, 0x0F
    shl edx, 8
    or eax, edx
    or eax, 0x00004000
    or eax, 0x00002000         ; high-speed
    or eax, 0x00008000         ; head-of-reclamation QH
    mov edx, r14d
    shl edx, 16
    or eax, edx
    mov [ehci_async_qh + 4], eax
    mov dword [ehci_async_qh + 8], 0x40000000
    lea eax, [ehci_td_bulk]
    mov [ehci_async_qh + 16], eax
    mov dword [ehci_async_qh + 20], 1
    mov dword [ehci_async_qh + 24], 0
    mov dword [ehci_async_qh + 28], 0

    call ehci_async_resume
    test eax, eax
    jnz .bulk_bad

    lea rdi, [ehci_td_bulk + 8]
    call ehci_wait_qtd
    test eax, eax
    jnz .bulk_done
    mov edx, [ehci_async_qh + 24]
    shr edx, 31
    jmp .bulk_done
.bulk_bad:
    mov eax, -1
    xor edx, edx
.bulk_done:
    test eax, eax
    jz .bulk_return
    mov ebx, eax
    lea rdi, [msg_ehci_bulk_error]
    call screen_print
    mov eax, [ehci_td_bulk + 8]
    call screen_print_hex64
    mov eax, ebx
    xor edx, edx
.bulk_return:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Enumerate EHCI direct high-speed root-port devices, locate one BOT Mass Storage
; interface and hand its endpoints to the MSC driver. Full/low-speed devices are
; handed to a companion controller; UHCI/OHCI enumeration is a later backend.
usb_ehci_enumerate:
    push rbx
    push r12
    push r13
    push r14
    push r15
    lea rdi, [msg_ehci_enum_start]
    call screen_print
    mov r12, [ehci_operational_base]
    test r12, r12
    jz .enum_done
    mov r13d, [ehci_port_count]
    xor r14d, r14d
.enum_port:
    cmp r14d, r13d
    jae .enum_done
    lea r15, [r12 + 0x44]
    mov eax, [r15 + r14 * 4]
    test eax, 1
    jz .enum_next
    inc qword [ehci_connected_count]
    lea rdi, [msg_ehci_connected]
    call screen_print

    ; Power port and clear W1C change bits.
    and eax, 0xFFFFFFD5
    or eax, 0x00001000
    mov [r15 + r14 * 4], eax
    mov ecx, 0x20000
.power_delay:
    pause
    loop .power_delay

    ; Port reset. Preserve power and avoid writing ones to W1C status bits.
    mov eax, [r15 + r14 * 4]
    and eax, 0xFFFFFFD5
    or eax, 0x00001100
    mov [r15 + r14 * 4], eax
    mov ecx, 0x20000
.reset_delay:
    pause
    loop .reset_delay
    mov eax, [r15 + r14 * 4]
    and eax, 0xFFFFFE55
    mov [r15 + r14 * 4], eax
    mov ecx, 0x20000
.release_delay:
    pause
    loop .release_delay

    mov eax, [r15 + r14 * 4]
    ; On standard EHCI controllers, a port that enabled after reset is high-speed.
    ; Full/low-speed devices remain disabled and must be handed to a companion.
    test eax, 0x00000004
    jz .route_companion
    inc qword [ehci_highspeed_count]
    lea rdi, [msg_ehci_highspeed]
    call screen_print

    ; GET_DESCRIPTOR(Device), first 8 bytes, address 0, EP0 MPS 64.
    mov byte [ehci_setup_dma + 0], 0x80
    mov byte [ehci_setup_dma + 1], 6
    mov word [ehci_setup_dma + 2], 0x0100
    mov word [ehci_setup_dma + 4], 0
    mov word [ehci_setup_dma + 6], 8
    xor edi, edi
    mov esi, 2
    mov edx, 64
    lea rcx, [ehci_setup_dma]
    lea r8, [ehci_enum_buffer]
    mov r9d, 8
    call usb_ehci_control_transfer
    test eax, eax
    jnz .enum_next
    inc qword [ehci_device_descriptor_count]
    lea rdi, [msg_ehci_device_descriptor]
    call screen_print
    cmp byte [ehci_enum_buffer + 7], 64
    jne .enum_next

    ; Assign a unique device address.
    mov eax, [ehci_next_address]
    cmp eax, 127
    ja .enum_next
    mov [ehci_current_address], eax
    mov byte [ehci_setup_dma + 0], 0
    mov byte [ehci_setup_dma + 1], 5
    mov word [ehci_setup_dma + 2], ax
    mov word [ehci_setup_dma + 4], 0
    mov word [ehci_setup_dma + 6], 0
    xor edi, edi
    mov esi, 2
    mov edx, 64
    lea rcx, [ehci_setup_dma]
    xor r8d, r8d
    xor r9d, r9d
    call usb_ehci_control_transfer
    test eax, eax
    jnz .enum_next
    inc dword [ehci_next_address]
    mov ecx, 0x80000
.address_delay:
    pause
    loop .address_delay

    ; Read the complete 18-byte device descriptor.
    mov byte [ehci_setup_dma + 0], 0x80
    mov byte [ehci_setup_dma + 1], 6
    mov word [ehci_setup_dma + 2], 0x0100
    mov word [ehci_setup_dma + 4], 0
    mov word [ehci_setup_dma + 6], 18
    mov edi, [ehci_current_address]
    mov esi, 2
    mov edx, 64
    lea rcx, [ehci_setup_dma]
    lea r8, [ehci_enum_buffer]
    mov r9d, 18
    call usb_ehci_control_transfer
    test eax, eax
    jnz .enum_next

    ; Read configuration descriptor header.
    mov byte [ehci_setup_dma + 0], 0x80
    mov byte [ehci_setup_dma + 1], 6
    mov word [ehci_setup_dma + 2], 0x0200
    mov word [ehci_setup_dma + 4], 0
    mov word [ehci_setup_dma + 6], 9
    mov edi, [ehci_current_address]
    mov esi, 2
    mov edx, 64
    lea rcx, [ehci_setup_dma]
    lea r8, [ehci_config_buffer]
    mov r9d, 9
    call usb_ehci_control_transfer
    test eax, eax
    jnz .enum_next
    movzx ebx, word [ehci_config_buffer + 2]
    cmp ebx, 9
    jb .enum_next
    cmp ebx, 1024
    ja .enum_next
    mov [ehci_config_length], ebx

    ; Read complete configuration descriptor.
    mov [ehci_setup_dma + 6], bx
    mov edi, [ehci_current_address]
    mov esi, 2
    mov edx, 64
    lea rcx, [ehci_setup_dma]
    lea r8, [ehci_config_buffer]
    mov r9d, ebx
    call usb_ehci_control_transfer
    test eax, eax
    jnz .enum_next
    inc qword [ehci_config_descriptor_count]
    lea rdi, [msg_ehci_config_descriptor]
    call screen_print

    ; Search descriptors for Mass Storage / SCSI transparent / BOT.
    mov byte [ehci_msc_in], 0
    mov byte [ehci_msc_out], 0
    movzx rbx, byte [ehci_config_buffer + 5]
    mov [ehci_config_value], bl
    mov r15d, 0
.parse_descriptor:
    cmp r15d, [ehci_config_length]
    jae .descriptors_done
    lea rbx, [ehci_config_buffer + r15]
    movzx ecx, byte [rbx]
    cmp ecx, 2
    jb .enum_next
    mov eax, r15d
    add eax, ecx
    cmp eax, [ehci_config_length]
    ja .enum_next
    movzx edx, byte [rbx + 1]
    cmp edx, 4
    je .parse_interface
    cmp edx, 5
    je .parse_endpoint
    jmp .descriptor_advance
.parse_interface:
    cmp ecx, 9
    jb .enum_next
    cmp byte [rbx + 5], 8
    jne .interface_not_msc
    cmp byte [rbx + 6], 6
    jne .interface_not_msc
    cmp byte [rbx + 7], 0x50
    jne .interface_not_msc
    mov byte [ehci_msc_interface_found], 1
    jmp .descriptor_advance
.interface_not_msc:
    mov byte [ehci_msc_interface_found], 0
    jmp .descriptor_advance
.parse_endpoint:
    cmp ecx, 7
    jb .enum_next
    cmp byte [ehci_msc_interface_found], 1
    jne .descriptor_advance
    mov al, [rbx + 3]
    and al, 3
    cmp al, 2
    jne .descriptor_advance
    mov al, [rbx + 2]
    test al, 0x80
    jz .save_bulk_out
    mov [ehci_msc_in], al
    movzx eax, word [rbx + 4]
    and eax, 0x07FF
    mov [ehci_msc_in_mps], eax
    jmp .descriptor_advance
.save_bulk_out:
    mov [ehci_msc_out], al
    movzx eax, word [rbx + 4]
    and eax, 0x07FF
    mov [ehci_msc_out_mps], eax
.descriptor_advance:
    add r15d, ecx
    jmp .parse_descriptor

.descriptors_done:
    cmp byte [ehci_msc_in], 0
    je .enum_next
    cmp byte [ehci_msc_out], 0
    je .enum_next
    inc qword [ehci_msc_interface_count]
    lea rdi, [msg_ehci_msc_found]
    call screen_print
    ; SET_CONFIGURATION.
    mov byte [ehci_setup_dma + 0], 0
    mov byte [ehci_setup_dma + 1], 9
    movzx eax, byte [ehci_config_value]
    mov [ehci_setup_dma + 2], ax
    mov word [ehci_setup_dma + 4], 0
    mov word [ehci_setup_dma + 6], 0
    mov edi, [ehci_current_address]
    mov esi, 2
    mov edx, 64
    lea rcx, [ehci_setup_dma]
    xor r8d, r8d
    xor r9d, r9d
    call usb_ehci_control_transfer
    test eax, eax
    jnz .enum_next

    ; Attach the discovered BOT interface to the SCSI/block-device layer.
    mov edi, [ehci_current_address]
    movzx esi, byte [ehci_msc_in]
    movzx edx, byte [ehci_msc_out]
    mov ecx, [ehci_msc_in_mps]
    mov r8d, [ehci_msc_out_mps]
    call msc_ehci_attach
    test eax, eax
    jnz .enum_attach_failed
    inc qword [ehci_msc_attach_count]
    lea rdi, [msg_ehci_msc_attached]
    call screen_print
    jmp .enum_done
.enum_attach_failed:
    lea rdi, [msg_ehci_msc_attach_failed]
    call screen_print
    jmp .enum_done

.route_companion:
    ; EHCI must hand Full/Low-Speed devices to its companion UHCI/OHCI.
    mov eax, [r15 + r14 * 4]
    and eax, 0xFFFFFFD5
    or eax, 0x00002000
    mov [r15 + r14 * 4], eax
.enum_next:
    inc r14d
    jmp .enum_port
.enum_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

section .rodata
msg_ehci_enum_start: db 'EHCI: root-port enumeration started.',10,0
msg_ehci_connected: db 'EHCI: connected root port.',10,0
msg_ehci_highspeed: db 'EHCI: high-speed device detected.',10,0
msg_ehci_device_descriptor: db 'EHCI: device descriptor read.',10,0
msg_ehci_config_descriptor: db 'EHCI: configuration descriptor read.',10,0
msg_ehci_msc_found: db 'EHCI: BOT Mass Storage interface found.',10,0
msg_ehci_msc_attached: db 'EHCI: Mass Storage disk registered.',10,0
msg_ehci_msc_attach_failed: db 'EHCI: Mass Storage attach failed.',10,0
msg_ehci_bulk_error: db 'EHCI: bulk qTD error token: ',0

section .bss
alignb 8
ehci_operational_base: resq 1
ehci_port_count:       resd 1
ehci_connected_count:  resq 1
ehci_highspeed_count:  resq 1
ehci_device_descriptor_count: resq 1
ehci_config_descriptor_count: resq 1
ehci_msc_interface_count: resq 1
ehci_msc_attach_count: resq 1
ehci_legacy_cap_ptr:   resd 1
ehci_next_address:     resd 1
ehci_current_address:  resd 1
ehci_config_length:    resd 1
ehci_config_value:     resb 1
ehci_msc_interface_found: resb 1
ehci_msc_in:           resb 1
ehci_msc_out:          resb 1
ehci_msc_in_mps:       resd 1
ehci_msc_out_mps:      resd 1

alignb 4096
ehci_setup_dma:        resb 8
alignb 4096
ehci_enum_buffer:      resb 4096
alignb 4096
ehci_config_buffer:    resb 4096
alignb 32
ehci_async_qh:         resb 64
alignb 32
ehci_td_setup:         resb 32
alignb 32
ehci_td_data:          resb 32
alignb 32
ehci_td_status:        resb 32
alignb 32
ehci_td_bulk:          resb 32
