BITS 64
default rel
extern screen_print
extern usb_ehci_bulk_transfer
extern blockdev_register
section .text
 global msc_build_cbw
 global msc_check_csw
 global msc_build_rw10

; RDI=CBW, ESI=tag, EDX=transfer size, CL=flags, R8B=LUN,
; R9=CDB source, R10B=CDB length. Returns 0/-1.
msc_build_cbw:
    push rbx
    cld
    test rdi, rdi
    jz .bad
    test r9, r9
    jz .bad
    test r10b, r10b
    jz .bad
    cmp r10b, 16
    ja .bad
    test cl, 0x7F             ; only the BOT direction bit is defined here
    jnz .bad
    cmp r8b, 15
    ja .bad
    mov rbx, rdi
    mov dword [rbx + 0], 0x43425355
    mov dword [rbx + 4], esi
    mov dword [rbx + 8], edx
    mov [rbx + 12], cl
    mov [rbx + 13], r8b
    mov [rbx + 14], r10b
    lea rdi, [rbx + 15]
    xor eax, eax
    mov ecx, 16
    rep stosb
    lea rdi, [rbx + 15]
    mov rsi, r9
    movzx ecx, r10b
    rep movsb
    xor eax, eax
    pop rbx
    ret
.bad:
    mov eax, -1
    pop rbx
    ret

; RDI=CSW, ESI=expected tag, RDX=optional residue output.
msc_check_csw:
    test rdi, rdi
    jz .csw_bad
    cmp dword [rdi + 0], 0x53425355
    jne .csw_bad
    cmp dword [rdi + 4], esi
    jne .csw_bad
    cmp byte [rdi + 12], 0
    jne .csw_bad
    test rdx, rdx
    jz .csw_no_residue
    mov eax, [rdi + 8]
    mov [rdx], eax
.csw_no_residue:
    xor eax, eax
    ret
.csw_bad:
    mov eax, -1
    ret

; RDI=10-byte CDB, RSI=LBA, EDX=sector count, ECX=0 READ / 1 WRITE.
msc_build_rw10:
    test rdi, rdi
    jz .rw_bad
    test edx, edx
    jz .rw_bad
    cmp edx, 0xFFFF
    ja .rw_bad
    mov rax, rsi
    shr rax, 32
    test eax, eax
    jnz .rw_bad
    mov byte [rdi + 0], 0x28
    test ecx, ecx
    jz .rw_opcode_ready
    mov byte [rdi + 0], 0x2A
.rw_opcode_ready:
    mov byte [rdi + 1], 0
    mov rax, rsi
    bswap eax
    mov [rdi + 2], eax
    mov byte [rdi + 6], 0
    mov ax, dx
    xchg al, ah
    mov [rdi + 7], ax
    mov byte [rdi + 9], 0
    xor eax, eax
    ret
.rw_bad:
    mov eax, -1
    ret


; ---------------------------------------------------------------------------
; EHCI Bulk-Only Transport bridge and SCSI block-device callbacks.
; Only one high-speed Mass Storage device is supported in this prototype.
; ---------------------------------------------------------------------------
extern usb_ehci_bulk_transfer
extern blockdev_register

section .text
 global msc_ehci_attach
 global msc_read_blocks
 global msc_write_blocks

; RDI=device address, RSI=bulk-IN endpoint, RDX=bulk-OUT endpoint,
; RCX=bulk-IN max packet, R8=bulk-OUT max packet.
msc_ehci_attach:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov [msc_device_address], dil
    mov [msc_bulk_in_ep], sil
    mov [msc_bulk_out_ep], dl
    mov [msc_bulk_in_mps], ecx
    mov [msc_bulk_out_mps], r8d
    mov byte [msc_in_toggle], 0
    mov byte [msc_out_toggle], 0
    mov dword [msc_next_tag], 1

    ; Validate the endpoint parameters before issuing SCSI commands.
    test sil, 0x80
    jz .attach_bad
    test dl, 0x80
    jnz .attach_bad
    cmp ecx, 8
    jb .attach_bad
    cmp r8d, 8
    jb .attach_bad
    cmp ecx, 1024
    ja .attach_bad
    cmp r8d, 1024
    ja .attach_bad

    ; TEST UNIT READY.
    lea rdi, [msc_cdb]
    xor eax, eax
    mov ecx, 16
    cld
    rep stosb
    lea rdi, [msc_cdb]
    mov esi, 6
    xor edx, edx
    xor ecx, ecx
    xor r8d, r8d
    call msc_bot_command
    test eax, eax
    jnz .attach_tur_failed

    ; INQUIRY (36 bytes).
    mov byte [msc_cdb], 0x12
    mov byte [msc_cdb + 4], 36
    lea rdi, [msc_cdb]
    mov esi, 6
    lea rdx, [msc_data_dma]
    mov ecx, 36
    mov r8d, 1
    call msc_bot_command
    test eax, eax
    jnz .attach_inquiry_failed

    ; READ CAPACITY(10), response fields are big-endian.
    lea rdi, [msc_cdb]
    xor eax, eax
    mov ecx, 16
    rep stosb
    mov byte [msc_cdb], 0x25
    lea rdi, [msc_cdb]
    mov esi, 10
    lea rdx, [msc_data_dma]
    mov ecx, 8
    mov r8d, 1
    call msc_bot_command
    test eax, eax
    jnz .attach_capacity_failed
    mov eax, [msc_data_dma + 4]
    bswap eax
    cmp eax, 512
    jne .attach_capacity_failed
    mov eax, [msc_data_dma]
    bswap eax
    cmp eax, 0xFFFFFFFE
    ja .attach_capacity_failed
    inc rax
    test rax, rax
    jz .attach_capacity_failed
    mov [msc_sector_count], rax

    ; Safe read-only verification of LBA 0 before publishing the device.
    xor edi, edi
    mov esi, 1
    lea rdx, [msc_data_dma]
    call msc_read_blocks
    test eax, eax
    jnz .attach_sector_read_failed
    lea rdi, [msc_sector_read_message]
    call screen_print

%ifdef ASMP_USB_AUTOTEST
    ; This runs only in CI against its disposable 64 MiB QEMU image.
    ; Write LBA 1, read it back, and compare all 512 bytes.
    lea rdi, [msc_test_write_dma]
    mov ecx, 512
    mov al, 0xA5
    cld
    rep stosb
    mov edi, 1
    mov esi, 1
    lea rdx, [msc_test_write_dma]
    call msc_write_blocks
    test eax, eax
    jnz .attach_rw_test_failed

    mov edi, 1
    mov esi, 1
    lea rdx, [msc_test_read_dma]
    call msc_read_blocks
    test eax, eax
    jnz .attach_rw_test_failed

    lea rsi, [msc_test_write_dma]
    lea rdi, [msc_test_read_dma]
    mov ecx, 512
    cld
    repe cmpsb
    jne .attach_rw_test_failed
    lea rdi, [msc_rw_test_message]
    call screen_print
%endif

    ; Publish the disk only after SCSI inquiry, capacity and sector I/O checks succeed.
    lea rdi, [msc_read_blocks]
    lea rsi, [msc_write_blocks]
    mov rdx, [msc_sector_count]
    mov ecx, 512
    call blockdev_register
    test eax, eax
    jnz .attach_register_failed
    lea rdi, [msc_attached_message]
    call screen_print
    xor eax, eax
    jmp .attach_done
.attach_tur_failed:
    lea rdi, [msc_tur_failed_message]
    call screen_print
    jmp .attach_bad
.attach_inquiry_failed:
    lea rdi, [msc_inquiry_failed_message]
    call screen_print
    jmp .attach_bad
.attach_capacity_failed:
    lea rdi, [msc_capacity_failed_message]
    call screen_print
    jmp .attach_bad
.attach_sector_read_failed:
    lea rdi, [msc_sector_read_failed_message]
    call screen_print
    jmp .attach_bad
.attach_register_failed:
    lea rdi, [msc_register_failed_message]
    call screen_print
    jmp .attach_bad
.attach_rw_test_failed:
    lea rdi, [msc_rw_test_failed_message]
    call screen_print
.attach_bad:
    mov eax, -1
.attach_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; msc_bot_command:
; RDI=CDB pointer, RSI=CDB length, RDX=data pointer or 0,
; RCX=data byte count, R8=0 no-data / 1 data-IN / 2 data-OUT.
; Returns EAX=0 on successful CBW, data phase and CSW.
msc_bot_command:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13d, esi
    mov r14, rdx
    mov r15d, ecx
    mov ebx, r8d
    cmp r13d, 1
    jb .bot_bad
    cmp r13d, 16
    ja .bot_bad
    cmp r15d, 16384
    ja .bot_bad
    cmp ebx, 2
    ja .bot_bad
    test r15d, r15d
    jz .no_data_direction
    test r14, r14
    jz .bot_bad
    test ebx, ebx
    jz .bot_bad
    jmp .bot_direction_ready
.no_data_direction:
    xor ebx, ebx
.bot_direction_ready:
    mov eax, [msc_next_tag]
    mov [msc_current_tag], eax
    inc dword [msc_next_tag]

    ; CBW: bit 7 is set only for a data-IN command.
    lea rdi, [msc_cbw_dma]
    mov esi, [msc_current_tag]
    mov edx, r15d
    xor ecx, ecx
    cmp ebx, 1
    jne .cbw_flags_ready
    mov ecx, 0x80
.cbw_flags_ready:
    xor r8d, r8d
    mov r9, r12
    mov r10, r13
    call msc_build_cbw
    test eax, eax
    jnz .bot_bad

    ; Send the 31-byte CBW to Bulk-OUT.
    movzx edi, byte [msc_device_address]
    movzx esi, byte [msc_bulk_out_ep]
    mov edx, [msc_bulk_out_mps]
    lea rcx, [msc_cbw_dma]
    mov r8d, 31
    movzx r9d, byte [msc_out_toggle]
    call usb_ehci_bulk_transfer
    test eax, eax
    jnz .bot_cbw_failed
    mov [msc_out_toggle], dl

    ; Optional data phase.
    test r15d, r15d
    jz .get_csw
    movzx edi, byte [msc_device_address]
    mov rdx, r14
    mov r8d, r15d
    cmp ebx, 1
    jne .data_out
    movzx esi, byte [msc_bulk_in_ep]
    mov ecx, [msc_bulk_in_mps]
    movzx r9d, byte [msc_in_toggle]
    mov edx, ecx
    mov rcx, r14
    call usb_ehci_bulk_transfer
    test eax, eax
    jnz .bot_data_in_failed
    mov [msc_in_toggle], dl
    jmp .get_csw
.data_out:
    movzx esi, byte [msc_bulk_out_ep]
    mov edx, [msc_bulk_out_mps]
    mov rcx, r14
    movzx r9d, byte [msc_out_toggle]
    call usb_ehci_bulk_transfer
    test eax, eax
    jnz .bot_data_out_failed
    mov [msc_out_toggle], dl

.get_csw:
    ; Read and validate the 13-byte CSW from Bulk-IN.
    movzx edi, byte [msc_device_address]
    movzx esi, byte [msc_bulk_in_ep]
    mov edx, [msc_bulk_in_mps]
    lea rcx, [msc_csw_dma]
    mov r8d, 13
    movzx r9d, byte [msc_in_toggle]
    call usb_ehci_bulk_transfer
    test eax, eax
    jnz .bot_csw_transfer_failed
    mov [msc_in_toggle], dl
    lea rdi, [msc_csw_dma]
    mov esi, [msc_current_tag]
    lea rdx, [msc_residue]
    call msc_check_csw
    test eax, eax
    jnz .bot_csw_invalid
    cmp dword [msc_residue], 0
    jne .bot_csw_residue
    xor eax, eax
    jmp .bot_done
.bot_cbw_failed:
    lea rdi, [msc_cbw_failed_message]
    call screen_print
    jmp .bot_bad
.bot_data_in_failed:
    lea rdi, [msc_data_in_failed_message]
    call screen_print
    jmp .bot_bad
.bot_data_out_failed:
    lea rdi, [msc_data_out_failed_message]
    call screen_print
    jmp .bot_bad
.bot_csw_transfer_failed:
    lea rdi, [msc_csw_transfer_failed_message]
    call screen_print
    jmp .bot_bad
.bot_csw_invalid:
    lea rdi, [msc_csw_invalid_message]
    call screen_print
    jmp .bot_bad
.bot_csw_residue:
    lea rdi, [msc_csw_residue_message]
    call screen_print
.bot_bad:
    mov eax, -1
.bot_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Block-device callback: RDI=LBA, RSI=sector count, RDX=destination buffer.
msc_read_blocks:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    test r13, r13
    jz .read_blocks_bad
.read_blocks_loop:
    lea rdi, [msc_cdb]
    mov rsi, r12
    mov edx, 1
    xor ecx, ecx
    call msc_build_rw10
    test eax, eax
    jnz .read_blocks_bad
    lea rdi, [msc_cdb]
    mov esi, 10
    mov rdx, r14
    mov ecx, 512
    mov r8d, 1
    call msc_bot_command
    test eax, eax
    jnz .read_blocks_bad
    inc r12
    add r14, 512
    dec r13
    jnz .read_blocks_loop
    xor eax, eax
    jmp .read_blocks_done
.read_blocks_bad:
    mov eax, -1
.read_blocks_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Block-device callback: RDI=LBA, RSI=sector count, RDX=source buffer.
msc_write_blocks:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    test r13, r13
    jz .write_blocks_bad
.write_blocks_loop:
    lea rdi, [msc_cdb]
    mov rsi, r12
    mov edx, 1
    mov ecx, 1
    call msc_build_rw10
    test eax, eax
    jnz .write_blocks_bad
    lea rdi, [msc_cdb]
    mov esi, 10
    mov rdx, r14
    mov ecx, 512
    mov r8d, 2
    call msc_bot_command
    test eax, eax
    jnz .write_blocks_bad
    inc r12
    add r14, 512
    dec r13
    jnz .write_blocks_loop
    xor eax, eax
    jmp .write_blocks_done
.write_blocks_bad:
    mov eax, -1
.write_blocks_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

section .rodata
msc_attached_message: db 'USB Mass Storage: SCSI disk registered (512-byte sectors).',10,0
msc_sector_read_message: db 'MSC: READ(10) sector 0 verification passed.',10,0
msc_rw_test_message: db 'MSC: disposable WRITE(10)/READ(10) compare passed.',10,0
msc_rw_test_failed_message: db 'MSC: disposable sector write/readback test failed.',10,0
msc_tur_failed_message: db 'MSC: TEST UNIT READY failed.',10,0
msc_inquiry_failed_message: db 'MSC: INQUIRY failed.',10,0
msc_capacity_failed_message: db 'MSC: READ CAPACITY or sector-size validation failed.',10,0
msc_sector_read_failed_message: db 'MSC: initial READ(10) sector test failed.',10,0
msc_register_failed_message: db 'MSC: block-device registration failed.',10,0
msc_cbw_failed_message: db 'MSC: CBW Bulk-OUT failed.',10,0
msc_data_in_failed_message: db 'MSC: data Bulk-IN failed.',10,0
msc_data_out_failed_message: db 'MSC: data Bulk-OUT failed.',10,0
msc_csw_transfer_failed_message: db 'MSC: CSW Bulk-IN failed.',10,0
msc_csw_invalid_message: db 'MSC: CSW signature/tag/status invalid.',10,0
msc_csw_residue_message: db 'MSC: CSW residue is non-zero.',10,0

section .bss
alignb 8
msc_device_address: resb 1
msc_bulk_in_ep:     resb 1
msc_bulk_out_ep:    resb 1
msc_in_toggle:      resb 1
msc_out_toggle:     resb 1
msc_bulk_in_mps:    resd 1
msc_bulk_out_mps:   resd 1
msc_next_tag:       resd 1
msc_current_tag:    resd 1
msc_residue:        resd 1
msc_sector_count:   resq 1

alignb 4096
msc_cbw_dma:        resb 512
alignb 4096
msc_csw_dma:        resb 512
alignb 4096
msc_data_dma:       resb 4096
alignb 4096
msc_test_write_dma: resb 4096
alignb 4096
msc_test_read_dma:  resb 4096
alignb 16
msc_cdb:            resb 16
