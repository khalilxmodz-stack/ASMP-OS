BITS 64
default rel

; FAT32 support for one mounted USB block device.
; Supported namespace: root directory, 8.3 short names, files up to 4096 bytes.
; Both a superfloppy BPB and an MBR FAT32 partition (types 0x0B/0x0C) are accepted.

extern blockdev_read
extern blockdev_write
extern blockdev_get_sector_count
extern screen_print
extern screen_putc
extern screen_print_hex64

section .text
global fat32_mount
global fat32_is_mounted
global fat32_cluster_lba
global fat32_sector_read
global fat32_sector_write
global fat32_read_file
global fat32_write_file
global fat32_list
%ifdef ASMP_USB_AUTOTEST
global fat32_autotest
%endif

; ---------------------------------------------------------------------------
; Mount a FAT32 superfloppy or the first valid FAT32 MBR partition.
; ---------------------------------------------------------------------------
fat32_mount:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov byte [fat32_mounted], 0
    xor edi, edi
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .mount_bad
    cmp word [fat32_sector_buffer + 510], 0xAA55
    jne .mount_bad
    call blockdev_get_sector_count
    test rax, rax
    jz .mount_bad
    mov [fat32_device_sectors], rax

%ifdef ASMP_USB_AUTOTEST
    ; Dump key BPB fields while diagnosing FAT32 mount on the disposable QEMU image.
    lea rdi, [msg_dbg_bps]
    call screen_print
    movzx eax, word [fat32_sector_buffer + 11]
    call screen_print_hex64
    lea rdi, [msg_dbg_spc]
    call screen_print
    movzx eax, byte [fat32_sector_buffer + 13]
    call screen_print_hex64
    lea rdi, [msg_dbg_reserved]
    call screen_print
    movzx eax, word [fat32_sector_buffer + 14]
    call screen_print_hex64
    lea rdi, [msg_dbg_fats]
    call screen_print
    movzx eax, byte [fat32_sector_buffer + 16]
    call screen_print_hex64
    lea rdi, [msg_dbg_rootent]
    call screen_print
    movzx eax, word [fat32_sector_buffer + 17]
    call screen_print_hex64
    lea rdi, [msg_dbg_total]
    call screen_print
    mov eax, [fat32_sector_buffer + 32]
    call screen_print_hex64
    lea rdi, [msg_dbg_fatsize]
    call screen_print
    mov eax, [fat32_sector_buffer + 36]
    call screen_print_hex64
    lea rdi, [msg_dbg_rootcluster]
    call screen_print
    mov eax, [fat32_sector_buffer + 44]
    call screen_print_hex64
    lea rdi, [msg_dbg_fsver]
    call screen_print
    movzx eax, word [fat32_sector_buffer + 42]
    call screen_print_hex64
    lea rdi, [msg_dbg_signature]
    call screen_print
    movzx eax, word [fat32_sector_buffer + 510]
    call screen_print_hex64
    lea rdi, [msg_dbg_capacity]
    call screen_print
    mov rax, [fat32_device_sectors]
    call screen_print_hex64
    mov al, 10
    call screen_putc
%endif

    ; First try a superfloppy (BPB starts at LBA 0).
    xor edi, edi
    mov rsi, [fat32_device_sectors]
    call fat32_parse_bpb
    test eax, eax
    jz .mount_ok

    ; Reload MBR because candidate BPBs reuse the sector buffer.
    xor r12d, r12d
.partition_loop:
    cmp r12d, 4
    jae .mount_bad
    xor edi, edi
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .mount_bad
    lea rbx, [fat32_sector_buffer + 446]
    imul r13d, r12d, 16
    add rbx, r13
    mov al, [rbx + 4]
    cmp al, 0x0B
    je .partition_type_ok
    cmp al, 0x0C
    jne .partition_next
.partition_type_ok:
    mov eax, [rbx + 8]
    mov r14d, [rbx + 12]
    test eax, eax
    jz .partition_next
    test r14d, r14d
    jz .partition_next
    mov rdx, rax
    add rdx, r14
    jc .partition_next
    cmp rdx, [fat32_device_sectors]
    ja .partition_next
    mov [fat32_candidate_start], rax
    mov [fat32_candidate_sectors], r14d
    mov rdi, rax
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .partition_next
    mov rdi, [fat32_candidate_start]
    mov esi, [fat32_candidate_sectors]
    call fat32_parse_bpb
    test eax, eax
    jz .mount_ok
.partition_next:
    inc r12d
    jmp .partition_loop

.mount_ok:
    mov byte [fat32_mounted], 1
    mov dword [fat32_next_free], 2
    xor eax, eax
    jmp .mount_done
.mount_bad:
    mov eax, -1
.mount_done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; RDI=absolute volume start, RSI=available sectors in partition/device.
; BPB is already in fat32_sector_buffer. EAX=0/-1.
fat32_parse_bpb:
    cmp word [fat32_sector_buffer + 510], 0xAA55
    jne .bpb_bad
    cmp word [fat32_sector_buffer + 11], 512
    jne .bpb_bad

    movzx eax, byte [fat32_sector_buffer + 13]
    test eax, eax
    jz .bpb_bad
    cmp eax, 128
    ja .bpb_bad
    lea edx, [rax - 1]
    test eax, edx
    jnz .bpb_bad
    mov [fat32_spc], eax

    movzx eax, word [fat32_sector_buffer + 14]
    test eax, eax
    jz .bpb_bad
    mov [fat32_reserved], eax

    movzx eax, byte [fat32_sector_buffer + 16]
    cmp eax, 1
    jb .bpb_bad
    cmp eax, 2
    ja .bpb_bad
    mov [fat32_fat_count], eax

    cmp word [fat32_sector_buffer + 17], 0
    jne .bpb_bad
    cmp word [fat32_sector_buffer + 22], 0
    jne .bpb_bad
    cmp word [fat32_sector_buffer + 42], 0
    jne .bpb_bad

    mov eax, [fat32_sector_buffer + 36]
    test eax, eax
    jz .bpb_bad
    mov [fat32_fat_size], eax

    mov eax, [fat32_sector_buffer + 44]
    cmp eax, 2
    jb .bpb_bad
    mov [fat32_root_cluster], eax

    mov eax, [fat32_sector_buffer + 32]
    test eax, eax
    jnz .total_ready
    movzx eax, word [fat32_sector_buffer + 19]
.total_ready:
    test eax, eax
    jz .bpb_bad
    mov [fat32_total_sectors], eax
    cmp rax, rsi
    ja .bpb_bad

    ; data_start_rel = reserved + (number_of_FATs * FAT_size).
    mov eax, [fat32_fat_count]
    mov ecx, [fat32_fat_size]
    imul rax, rcx
    jo .bpb_bad
    mov ecx, [fat32_reserved]
    add rax, rcx
    jc .bpb_bad
    mov edx, [fat32_total_sectors]
    cmp rax, rdx
    jae .bpb_bad
    mov [fat32_data_start_rel], eax

    ; Cluster count and maximum legal cluster number.
    mov ecx, [fat32_total_sectors]
    sub rcx, rax
    xor edx, edx
    mov eax, ecx
    div dword [fat32_spc]
    test eax, eax
    jz .bpb_bad
    cmp eax, 0x0FFFFFF0
    jae .bpb_bad
    mov [fat32_cluster_count], eax
    lea edx, [rax + 1]
    mov [fat32_max_cluster], edx
    mov eax, [fat32_root_cluster]
    cmp eax, edx
    ja .bpb_bad

    ; The FAT must have an entry for every data cluster plus entries 0 and 1.
    mov eax, [fat32_fat_size]
    shl rax, 7                  ; 128 FAT32 entries per 512-byte sector
    mov edx, [fat32_cluster_count]
    add edx, 2
    cmp rax, rdx
    jb .bpb_bad

    ; Cache partition and absolute FAT/data starts.
    mov [fat32_volume_start], rdi
    mov eax, [fat32_total_sectors]
    mov [fat32_volume_sectors], rax
    mov rax, rdi
    mov ecx, [fat32_reserved]
    add rax, rcx
    jc .bpb_bad
    mov [fat32_fat_start], rax
    mov eax, [fat32_data_start_rel]
    add rax, rdi
    jc .bpb_bad
    mov [fat32_data_start], rax
    movzx eax, word [fat32_sector_buffer + 48]
    mov [fat32_fsinfo_sector], eax
    movzx eax, word [fat32_sector_buffer + 50]
    mov [fat32_backup_boot_sector], eax
    xor eax, eax
    ret
.bpb_bad:
    mov eax, -1
    ret

fat32_is_mounted:
    movzx eax, byte [fat32_mounted]
    ret

; RDI=cluster -> RAX=absolute first LBA of that cluster, or -1.
fat32_cluster_lba:
    cmp byte [fat32_mounted], 1
    jne .cluster_bad
    cmp rdi, 2
    jb .cluster_bad
    cmp edi, [fat32_max_cluster]
    ja .cluster_bad
    sub rdi, 2
    mov ecx, [fat32_spc]
    imul rdi, rcx
    jo .cluster_bad
    add rdi, [fat32_data_start]
    jc .cluster_bad
    mov rax, rdi
    ret
.cluster_bad:
    mov rax, -1
    ret

fat32_sector_read:
    cmp byte [fat32_mounted], 1
    jne .sector_read_bad
    jmp blockdev_read
.sector_read_bad:
    mov eax, -1
    ret

fat32_sector_write:
    cmp byte [fat32_mounted], 1
    jne .sector_write_bad
    jmp blockdev_write
.sector_write_bad:
    mov eax, -1
    ret

; RDI=cluster -> EAX=next FAT entry (low 28 bits), -1 on I/O/range error.
fat32_get_next_cluster:
    push rbx
    push r12
    push r13
    cmp byte [fat32_mounted], 1
    jne .get_bad
    mov r12d, edi
    cmp r12d, 2
    jb .get_bad
    cmp r12d, [fat32_max_cluster]
    ja .get_bad
    mov eax, r12d
    shl rax, 2
    mov r13d, eax
    and r13d, 511
    shr rax, 9
    add rax, [fat32_fat_start]
    mov rbx, rax
    mov rdi, rbx
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .get_bad
    mov eax, [fat32_sector_buffer + r13]
    and eax, 0x0FFFFFFF
    jmp .get_done
.get_bad:
    mov eax, -1
.get_done:
    pop r13
    pop r12
    pop rbx
    ret

; RDI=cluster, RSI=new low-28-bit value. Updates every FAT copy.
fat32_set_next_cluster:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp byte [fat32_mounted], 1
    jne .set_bad
    mov r12d, edi
    mov r13d, esi
    and r13d, 0x0FFFFFFF
    cmp r12d, 2
    jb .set_bad
    cmp r12d, [fat32_max_cluster]
    ja .set_bad
    mov eax, r12d
    shl rax, 2
    mov r15d, eax
    and r15d, 511
    shr rax, 9
    mov [fat32_work_fat_sector], rax
    xor r14d, r14d
.copy_loop:
    cmp r14d, [fat32_fat_count]
    jae .set_ok
    mov eax, r14d
    mov ecx, [fat32_fat_size]
    imul rax, rcx
    add rax, [fat32_fat_start]
    add rax, [fat32_work_fat_sector]
    mov rbx, rax
    mov rdi, rbx
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .set_bad
    mov eax, [fat32_sector_buffer + r15]
    and eax, 0xF0000000
    or eax, r13d
    mov [fat32_sector_buffer + r15], eax
    mov rdi, rbx
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_write
    test eax, eax
    jnz .set_bad
    inc r14d
    jmp .copy_loop
.set_ok:
    xor eax, eax
    jmp .set_done
.set_bad:
    mov eax, -1
.set_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Allocate one free cluster, mark it EOC. EAX=cluster or -1.
fat32_allocate_cluster:
    push r12
    push r13
    sub rsp, 8
    cmp byte [fat32_mounted], 1
    jne .alloc_bad
    mov r12d, [fat32_next_free]
    cmp r12d, 2
    jae .hint_ok
    mov r12d, 2
.hint_ok:
    mov r13d, [fat32_cluster_count]
.scan:
    test r13d, r13d
    jz .alloc_bad
    mov edi, r12d
    call fat32_get_next_cluster
    cmp eax, -1
    je .alloc_bad
    test eax, eax
    jz .free_found
    inc r12d
    cmp r12d, [fat32_max_cluster]
    jbe .candidate_ready
    mov r12d, 2
.candidate_ready:
    dec r13d
    jmp .scan
.free_found:
    mov edi, r12d
    mov esi, 0x0FFFFFFF
    call fat32_set_next_cluster
    test eax, eax
    jnz .alloc_bad
    mov eax, r12d
    inc eax
    cmp eax, [fat32_max_cluster]
    jbe .save_hint
    mov eax, 2
.save_hint:
    mov [fat32_next_free], eax
    mov eax, r12d
    jmp .alloc_done
.alloc_bad:
    mov eax, -1
.alloc_done:
    add rsp, 8
    pop r13
    pop r12
    ret

; Free a linked chain at RDI. Stops at EOC; bounded by cluster count.
fat32_free_chain:
    push rbx
    push r12
    push r13
    mov r12d, edi
    mov r13d, [fat32_cluster_count]
.free_loop:
    cmp r12d, 2
    jb .free_ok
    cmp r12d, [fat32_max_cluster]
    ja .free_bad
    test r13d, r13d
    jz .free_bad
    mov edi, r12d
    call fat32_get_next_cluster
    cmp eax, -1
    je .free_bad
    mov ebx, eax
    mov edi, r12d
    xor esi, esi
    call fat32_set_next_cluster
    test eax, eax
    jnz .free_bad
    cmp ebx, 0x0FFFFFF8
    jae .free_ok
    cmp ebx, 2
    jb .free_bad
    mov r12d, ebx
    dec r13d
    jmp .free_loop
.free_ok:
    xor eax, eax
    jmp .free_done
.free_bad:
    mov eax, -1
.free_done:
    pop r13
    pop r12
    pop rbx
    ret

; Convert an ASCII filename into a padded uppercase 8.3 name.
; RDI=input, output fat32_short_name, EAX=0/-1.
fat32_make_short_name:
    push rbx
    push r12
    push r13
    push r14
    push r15
    test rdi, rdi
    jz .name_bad
    mov rbx, rdi
    lea rdi, [fat32_short_name]
    mov al, ' '
    mov ecx, 11
    cld
    rep stosb
    xor r12d, r12d             ; base length
    xor r13d, r13d             ; extension length
    xor r14d, r14d             ; dot seen
.name_loop:
    mov al, [rbx]
    test al, al
    jz .name_end
    inc rbx
    cmp al, '.'
    je .name_dot
    cmp al, 'a'
    jb .name_upper_ready
    cmp al, 'z'
    ja .name_upper_ready
    sub al, 32
.name_upper_ready:
    cmp al, 'A'
    jb .name_digit_check
    cmp al, 'Z'
    jbe .name_char_ok
.name_digit_check:
    cmp al, '0'
    jb .name_symbol_check
    cmp al, '9'
    jbe .name_char_ok
.name_symbol_check:
    cmp al, '_'
    je .name_char_ok
    cmp al, '-'
    je .name_char_ok
    cmp al, '$'
    je .name_char_ok
    cmp al, '~'
    jne .name_bad
.name_char_ok:
    test r14d, r14d
    jnz .name_extension
    cmp r12d, 8
    jae .name_bad
    lea rdi, [fat32_short_name]
    mov [rdi + r12], al
    inc r12d
    jmp .name_loop
.name_extension:
    cmp r13d, 3
    jae .name_bad
    lea rdi, [fat32_short_name + 8]
    mov [rdi + r13], al
    inc r13d
    jmp .name_loop
.name_dot:
    test r14d, r14d
    jnz .name_bad
    test r12d, r12d
    jz .name_bad
    mov r14d, 1
    jmp .name_loop
.name_end:
    test r12d, r12d
    jz .name_bad
    test r14d, r14d
    jz .name_ok
    test r13d, r13d
    jz .name_bad
.name_ok:
    xor eax, eax
    jmp .name_done
.name_bad:
    mov eax, -1
.name_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Locate a root-directory short entry.
; Uses fat32_short_name. Returns EAX=0 existing, 1 free slot, -1 error/full.
; Stores directory sector/offset, old cluster/size and attributes.
fat32_find_root_entry:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov byte [fat32_found_existing], 0
    mov byte [fat32_free_slot_found], 0
    mov dword [fat32_old_cluster], 0
    mov dword [fat32_old_size], 0
    mov r12d, [fat32_root_cluster]
.cluster_loop:
    mov edi, r12d
    call fat32_cluster_lba
    cmp rax, -1
    je .find_bad
    mov r15, rax
    xor r13d, r13d
.sector_loop:
    cmp r13d, [fat32_spc]
    jae .next_cluster
    lea rbx, [r15 + r13]
    mov rdi, rbx
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .find_bad
    xor r14d, r14d
.entry_loop:
    cmp r14d, 512
    jae .sector_next
    mov al, [fat32_sector_buffer + r14]
    test al, al
    jz .end_marker
    cmp al, 0xE5
    je .remember_free
    mov al, [fat32_sector_buffer + r14 + 11]
    cmp al, 0x0F
    je .entry_next
    test al, 0x08
    jnz .entry_next
    lea rsi, [fat32_short_name]
    lea rdi, [fat32_sector_buffer + r14]
    mov ecx, 11
    cld
    repe cmpsb
    je .entry_found
    jmp .entry_next
.remember_free:
    cmp byte [fat32_free_slot_found], 1
    je .entry_next
    mov byte [fat32_free_slot_found], 1
    mov [fat32_dir_entry_lba], rbx
    mov [fat32_dir_entry_offset], r14d
    jmp .entry_next
.end_marker:
    mov byte [fat32_free_slot_found], 1
    mov [fat32_dir_entry_lba], rbx
    mov [fat32_dir_entry_offset], r14d
    mov eax, 1
    jmp .find_done
.entry_found:
    mov byte [fat32_found_existing], 1
    mov [fat32_dir_entry_lba], rbx
    mov [fat32_dir_entry_offset], r14d
    mov al, [fat32_sector_buffer + r14 + 11]
    mov [fat32_found_attr], al
    mov eax, [fat32_sector_buffer + r14 + 20]
    shl eax, 16
    movzx edx, word [fat32_sector_buffer + r14 + 26]
    or eax, edx
    mov [fat32_old_cluster], eax
    mov eax, [fat32_sector_buffer + r14 + 28]
    mov [fat32_old_size], eax
    xor eax, eax
    jmp .find_done
.entry_next:
    add r14d, 32
    jmp .entry_loop
.sector_next:
    inc r13d
    jmp .sector_loop
.next_cluster:
    mov edi, r12d
    call fat32_get_next_cluster
    cmp eax, -1
    je .find_bad
    cmp eax, 0x0FFFFFF8
    jae .find_end
    cmp eax, 2
    jb .find_bad
    mov r12d, eax
    jmp .cluster_loop
.find_end:
    cmp byte [fat32_free_slot_found], 1
    je .find_free
    mov eax, -1
    jmp .find_done
.find_free:
    mov eax, 1
    jmp .find_done
.find_bad:
    mov eax, -1
.find_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; RDI=filename, RSI=destination. Returns RAX=file size, -1 on error/not found.
fat32_read_file:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp byte [fat32_mounted], 1
    jne .read_bad
    mov r13, rsi
    test r13, r13
    jz .read_bad
    call fat32_make_short_name
    test eax, eax
    jnz .read_bad
    call fat32_find_root_entry
    test eax, eax
    jnz .read_bad
    mov eax, [fat32_old_size]
    cmp eax, 4096
    ja .read_bad
    mov [fat32_work_size], eax
    mov r14d, eax
    test r14d, r14d
    jz .read_empty
    mov r12d, [fat32_old_cluster]
    cmp r12d, 2
    jb .read_bad
    mov rbx, r13
.cluster_read_loop:
    mov edi, r12d
    call fat32_cluster_lba
    cmp rax, -1
    je .read_bad
    mov [fat32_work_lba], rax
    xor r15d, r15d
.sector_read_loop:
    cmp r15d, [fat32_spc]
    jae .read_next_cluster
    test r14d, r14d
    jz .read_complete
    mov rdi, [fat32_work_lba]
    add rdi, r15
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .read_bad
    mov eax, r14d
    cmp eax, 512
    jbe .read_copy_count
    mov eax, 512
.read_copy_count:
    mov [fat32_copy_count], eax
    lea rsi, [fat32_sector_buffer]
    mov rdi, rbx
    mov ecx, eax
    cld
    rep movsb
    mov eax, [fat32_copy_count]
    add rbx, rax
    sub r14d, eax
    inc r15d
    jmp .sector_read_loop
.read_next_cluster:
    test r14d, r14d
    jz .read_complete
    mov edi, r12d
    call fat32_get_next_cluster
    cmp eax, -1
    je .read_bad
    cmp eax, 0x0FFFFFF8
    jae .read_bad
    cmp eax, 2
    jb .read_bad
    mov r12d, eax
    jmp .cluster_read_loop
.read_empty:
    xor eax, eax
    jmp .read_done
.read_complete:
    mov eax, [fat32_work_size]
    jmp .read_done
.read_bad:
    mov rax, -1
.read_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; RDI=filename, RSI=data, RDX=length (0..4096). Returns EAX=0/-1.
; Uses copy-on-write: write a fresh cluster chain, switch the directory entry,
; then release the previous chain. Root directory only; no subdirectories/LFN.
fat32_write_file:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp byte [fat32_mounted], 1
    jne .write_bad
    mov r12, rdi
    mov r13, rsi
    mov r14d, edx
    cmp r14d, 4096
    ja .write_bad
    test r13, r13
    jz .write_bad
    mov rdi, r12
    call fat32_make_short_name
    test eax, eax
    jnz .write_bad
    call fat32_find_root_entry
    cmp eax, -1
    je .write_bad
    cmp byte [fat32_found_existing], 1
    jne .directory_slot_ok
    mov al, [fat32_found_attr]
    test al, 0x11              ; read-only or directory
    jnz .write_bad
.directory_slot_ok:
    mov eax, [fat32_old_cluster]
    mov [fat32_previous_cluster], eax

    ; How many clusters are needed for the new content?
    mov eax, [fat32_spc]
    shl eax, 9
    mov ecx, eax
    test ecx, ecx
    jz .write_bad
    mov eax, r14d
    test eax, eax
    jz .cluster_count_ready
    add eax, ecx
    dec eax
    xor edx, edx
    div ecx
.cluster_count_ready:
    cmp eax, 8
    ja .write_bad
    mov [fat32_new_chain_count], eax
    mov dword [fat32_chain_index], 0
    mov dword [fat32_allocated_count], 0

    ; Allocate and link a new chain without destroying the old file.
.allocate_loop:
    mov eax, [fat32_chain_index]
    cmp eax, [fat32_new_chain_count]
    jae .allocation_done
    call fat32_allocate_cluster
    cmp eax, -1
    je .allocation_failed
    mov ebx, [fat32_chain_index]
    mov [fat32_new_chain + rbx * 4], eax
    inc dword [fat32_allocated_count]
    test ebx, ebx
    jz .first_cluster
    mov edi, [fat32_new_chain + rbx * 4 - 4]
    mov esi, eax
    call fat32_set_next_cluster
    test eax, eax
    jnz .allocation_failed
.first_cluster:
    inc dword [fat32_chain_index]
    jmp .allocate_loop
.allocation_done:

    ; Fill every sector of every new cluster (zero-padding the final cluster).
    mov [fat32_io_pointer], r13
    mov [fat32_io_remaining], r14d
    mov dword [fat32_chain_index], 0
.write_cluster_loop:
    mov ebx, [fat32_chain_index]
    cmp ebx, [fat32_new_chain_count]
    jae .data_written
    mov edi, [fat32_new_chain + rbx * 4]
    call fat32_cluster_lba
    cmp rax, -1
    je .allocation_failed
    mov [fat32_work_lba], rax
    mov dword [fat32_sector_index], 0
.write_sector_loop:
    lea rdi, [fat32_sector_buffer]
    xor eax, eax
    mov ecx, 128
    cld
    rep stosd
    mov eax, [fat32_io_remaining]
    test eax, eax
    jz .sector_data_ready
    cmp eax, 512
    jbe .write_copy_count
    mov eax, 512
.write_copy_count:
    mov [fat32_copy_count], eax
    mov rsi, [fat32_io_pointer]
    lea rdi, [fat32_sector_buffer]
    mov ecx, eax
    rep movsb
    mov [fat32_io_pointer], rsi
    mov eax, [fat32_copy_count]
    sub [fat32_io_remaining], eax
.sector_data_ready:
    mov edi, [fat32_work_lba]
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_write
    test eax, eax
    jnz .allocation_failed
    inc qword [fat32_work_lba]
    inc dword [fat32_sector_index]
    mov eax, [fat32_sector_index]
    cmp eax, [fat32_spc]
    jb .write_sector_loop
    inc dword [fat32_chain_index]
    jmp .write_cluster_loop
.data_written:

    ; Update the directory slot only after all file data is written.
    mov rdi, [fat32_dir_entry_lba]
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .allocation_failed
    mov ebx, [fat32_dir_entry_offset]
    lea rdi, [fat32_sector_buffer + rbx]
    xor eax, eax
    mov ecx, 8
    cld
    rep stosd
    lea rdi, [fat32_sector_buffer + rbx]
    lea rsi, [fat32_short_name]
    mov ecx, 11
    rep movsb
    mov byte [fat32_sector_buffer + rbx + 11], 0x20
    mov word [fat32_sector_buffer + rbx + 16], 0x0021
    mov word [fat32_sector_buffer + rbx + 18], 0x0021
    mov word [fat32_sector_buffer + rbx + 24], 0x0021
    mov eax, [fat32_new_chain_count]
    test eax, eax
    jz .directory_empty_file
    mov eax, [fat32_new_chain]
    jmp .directory_cluster_ready
.directory_empty_file:
    xor eax, eax
.directory_cluster_ready:
    mov edx, eax
    shr edx, 16
    mov [fat32_sector_buffer + rbx + 20], dx
    mov [fat32_sector_buffer + rbx + 26], ax
    mov eax, r14d
    mov [fat32_sector_buffer + rbx + 28], eax
    mov rdi, [fat32_dir_entry_lba]
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_write
    test eax, eax
    jnz .directory_commit_failed

    ; New entry is now committed; old data can be reclaimed.
    mov edi, [fat32_previous_cluster]
    test edi, edi
    jz .update_fsinfo
    call fat32_free_chain
.update_fsinfo:
    call fat32_update_fsinfo
    xor eax, eax
    jmp .write_done

.allocation_failed:
    ; Roll back every cluster allocated for the replacement file.
    mov dword [fat32_chain_index], 0
.rollback_loop:
    mov ebx, [fat32_chain_index]
    cmp ebx, [fat32_allocated_count]
    jae .write_bad
    mov edi, [fat32_new_chain + rbx * 4]
    xor esi, esi
    call fat32_set_next_cluster
    inc dword [fat32_chain_index]
    jmp .rollback_loop
.directory_commit_failed:
    ; A failed metadata transaction may still have reached the disk. Keep the
    ; replacement chain allocated rather than risk a directory entry pointing
    ; to free clusters.
    mov eax, -1
    jmp .write_done
.write_bad:
    mov eax, -1
.write_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Make the FSInfo free-count unknown after allocation/free. This is safer than
; leaving a stale free count; filesystems can recalculate it on their next mount.
fat32_update_fsinfo:
    push rbx
    push r12
    sub rsp, 8
    movzx eax, word [fat32_fsinfo_sector]
    cmp eax, 0xFFFF
    je .fsinfo_done
    cmp eax, 0
    je .fsinfo_done
    cmp eax, [fat32_reserved]
    jae .fsinfo_done
    mov rax, [fat32_volume_start]
    movzx edx, word [fat32_fsinfo_sector]
    add rax, rdx
    mov r12, rax
    mov rdi, r12
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .fsinfo_done
    cmp dword [fat32_sector_buffer], 0x41615252
    jne .fsinfo_done
    cmp dword [fat32_sector_buffer + 484], 0x61417272
    jne .fsinfo_done
    mov dword [fat32_sector_buffer + 488], 0xFFFFFFFF
    mov eax, [fat32_next_free]
    mov [fat32_sector_buffer + 492], eax
    mov rdi, r12
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_write

    ; Also update the backup FSInfo when the BPB advertises a valid backup boot sector.
    movzx eax, word [fat32_backup_boot_sector]
    cmp eax, 0
    je .fsinfo_done
    cmp eax, 0xFFFF
    je .fsinfo_done
    movzx edx, word [fat32_fsinfo_sector]
    add eax, edx
    cmp eax, [fat32_reserved]
    jae .fsinfo_done
    mov rax, [fat32_volume_start]
    movzx edx, word [fat32_backup_boot_sector]
    movzx ecx, word [fat32_fsinfo_sector]
    add rdx, rcx
    add rax, rdx
    mov r12, rax
    mov rdi, r12
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .fsinfo_done
    cmp dword [fat32_sector_buffer], 0x41615252
    jne .fsinfo_done
    cmp dword [fat32_sector_buffer + 484], 0x61417272
    jne .fsinfo_done
    mov dword [fat32_sector_buffer + 488], 0xFFFFFFFF
    mov eax, [fat32_next_free]
    mov [fat32_sector_buffer + 492], eax
    mov rdi, r12
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_write
.fsinfo_done:
    add rsp, 8
    pop r12
    pop rbx
    ret

; Print root directory entries as 8.3 names.
fat32_list:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp byte [fat32_mounted], 1
    jne .list_done
    mov r12d, [fat32_root_cluster]
.list_cluster:
    mov edi, r12d
    call fat32_cluster_lba
    cmp rax, -1
    je .list_done
    mov r15, rax
    xor r13d, r13d
.list_sector:
    cmp r13d, [fat32_spc]
    jae .list_next_cluster
    lea rbx, [r15 + r13]
    mov rdi, rbx
    mov esi, 1
    lea rdx, [fat32_sector_buffer]
    call blockdev_read
    test eax, eax
    jnz .list_done
    xor r14d, r14d
.list_entry:
    cmp r14d, 512
    jae .list_sector_next
    mov al, [fat32_sector_buffer + r14]
    test al, al
    jz .list_done
    cmp al, 0xE5
    je .list_entry_next
    mov al, [fat32_sector_buffer + r14 + 11]
    cmp al, 0x0F
    je .list_entry_next
    test al, 0x08
    jnz .list_entry_next

    ; Copy base name, trim spaces, add extension when present.
    lea rdi, [fat32_list_name]
    xor r15d, r15d
    xor ecx, ecx
.base_copy:
    cmp ecx, 8
    jae .base_done
    mov al, [fat32_sector_buffer + r14 + rcx]
    cmp al, ' '
    je .base_done
    mov [rdi + r15], al
    inc r15d
    inc ecx
    jmp .base_copy
.base_done:
    mov al, [fat32_sector_buffer + r14 + 8]
    cmp al, ' '
    je .list_name_end
    mov byte [rdi + r15], '.'
    inc r15d
    mov ecx, 8
.ext_copy:
    cmp ecx, 11
    jae .list_name_end
    mov al, [fat32_sector_buffer + r14 + rcx]
    cmp al, ' '
    je .list_name_end
    mov [rdi + r15], al
    inc r15d
    inc ecx
    jmp .ext_copy
.list_name_end:
    mov byte [rdi + r15], 0
    lea rdi, [fat32_list_name]
    call screen_print
    mov al, 10
    call screen_putc
    ; Restore root cluster sector base after screen routines.
    mov edi, r12d
    call fat32_cluster_lba
    mov r15, rax
.list_entry_next:
    add r14d, 32
    jmp .list_entry
.list_sector_next:
    inc r13d
    jmp .list_sector
.list_next_cluster:
    mov edi, r12d
    call fat32_get_next_cluster
    cmp eax, -1
    je .list_done
    cmp eax, 0x0FFFFFF8
    jae .list_done
    cmp eax, 2
    jb .list_done
    mov r12d, eax
    jmp .list_cluster
.list_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

%ifdef ASMP_USB_AUTOTEST
; Creates a small real FAT32 file, reads it back and compares all bytes.
fat32_autotest:
    push rbx
    push r12
    push r13
    cmp byte [fat32_mounted], 1
    jne .test_bad
    lea rdi, [fat32_test_name]
    lea rsi, [fat32_test_content]
    mov edx, fat32_test_content_len
    call fat32_write_file
    test eax, eax
    jnz .test_bad
    lea rdi, [fat32_test_name]
    lea rsi, [fat32_test_buffer]
    call fat32_read_file
    cmp rax, fat32_test_content_len
    jne .test_bad
    lea rsi, [fat32_test_content]
    lea rdi, [fat32_test_buffer]
    mov ecx, fat32_test_content_len
    cld
    repe cmpsb
    jne .test_bad
    lea rdi, [fat32_test_pass_message]
    call screen_print
    xor eax, eax
    jmp .test_done
.test_bad:
    lea rdi, [fat32_test_fail_message]
    call screen_print
    mov eax, -1
.test_done:
    pop r13
    pop r12
    pop rbx
    ret
%endif

section .rodata
fat32_test_name: db 'ASMPTEST.TXT',0
fat32_test_content: db 'ASMP-OS FAT32 persistence test',10
fat32_test_content_len equ $ - fat32_test_content
%ifdef ASMP_USB_AUTOTEST
msg_dbg_bps: db 'FAT32DBG BPS=',0
msg_dbg_spc: db ' SPC=',0
msg_dbg_reserved: db ' RSV=',0
msg_dbg_fats: db ' FATS=',0
msg_dbg_rootent: db ' ROOTENT=',0
msg_dbg_total: db ' TOTAL32=',0
msg_dbg_fatsize: db ' FATSZ32=',0
msg_dbg_rootcluster: db ' ROOTCLUS=',0
msg_dbg_fsver: db ' FSVER=',0
msg_dbg_signature: db ' SIG=',0
msg_dbg_capacity: db ' CAP=',0
%endif
fat32_mounted_message: db 'FAT32: volume mounted.',10,0
fat32_not_mounted_message: db 'FAT32: no supported volume; USB block disk remains available.',10,0
%ifdef ASMP_USB_AUTOTEST
fat32_test_pass_message: db 'FAT32: file create/write/read/compare passed.',10,0
fat32_test_fail_message: db 'FAT32: file persistence self-test failed.',10,0
%endif

section .bss
alignb 4096
fat32_sector_buffer:       resb 512
alignb 8
fat32_volume_start:        resq 1
fat32_volume_sectors:      resq 1
fat32_device_sectors:      resq 1
fat32_fat_start:           resq 1
fat32_data_start:          resq 1
fat32_candidate_start:     resq 1
fat32_work_lba:            resq 1
fat32_work_fat_sector:     resq 1
fat32_io_pointer:          resq 1
fat32_spc:                 resd 1
fat32_reserved:            resd 1
fat32_fat_count:           resd 1
fat32_fat_size:            resd 1
fat32_root_cluster:        resd 1
fat32_total_sectors:       resd 1
fat32_data_start_rel:      resd 1
fat32_cluster_count:       resd 1
fat32_max_cluster:         resd 1
fat32_next_free:           resd 1
fat32_fsinfo_sector:       resd 1
fat32_backup_boot_sector:  resd 1
fat32_candidate_sectors:   resd 1
fat32_dir_entry_offset:    resd 1
fat32_old_cluster:         resd 1
fat32_old_size:            resd 1
fat32_previous_cluster:    resd 1
fat32_new_chain_count:     resd 1
fat32_allocated_count:     resd 1
fat32_chain_index:         resd 1
fat32_io_remaining:        resd 1
fat32_sector_index:        resd 1
fat32_copy_count:          resd 1
fat32_work_size:           resd 1
fat32_found_attr:          resb 1
fat32_mounted:              resb 1
fat32_found_existing:       resb 1
fat32_free_slot_found:      resb 1
fat32_short_name:           resb 11
fat32_list_name:            resb 16
alignb 16
fat32_dir_entry_lba:        resq 1
fat32_new_chain:            resd 8
%ifdef ASMP_USB_AUTOTEST
alignb 16
fat32_test_buffer:          resb 4096
%endif
