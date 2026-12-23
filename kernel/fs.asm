BITS 64
default rel
%define FS_MAX_FILES 16
%define FS_NAME_LEN 32
%define FS_DATA_LEN 4096

section .text
 global fs_init
 global fs_write
 global fs_read
 global fs_list
 global fs_cat
 extern screen_print
 extern screen_putc
extern fat32_is_mounted
extern fat32_read_file
extern fat32_write_file
extern fat32_list

fs_init:
    lea rdi, [fs_used]
    xor eax, eax
    mov ecx, FS_MAX_FILES
    cld
    rep stosb
    ret

fs_write:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    call fat32_is_mounted
    test eax, eax
    jz .write_ramfs
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    call fat32_write_file
    jmp .write_done
.write_ramfs:
    cmp r14, FS_DATA_LEN
    ja .write_fail
    test r12, r12
    jz .write_fail
    mov rdi, r12
    call fs_find
    cmp eax, -1
    jne .existing_slot
    xor ebx, ebx
.find_free:
    cmp ebx, FS_MAX_FILES
    jae .write_fail
    lea rdx, [fs_used]
    cmp byte [rdx + rbx], 0
    je .slot_ready
    inc ebx
    jmp .find_free
.existing_slot:
    mov ebx, eax
.slot_ready:
    lea rdx, [fs_used]
    mov byte [rdx + rbx], 1
    mov rdx, rbx
    shl rdx, 5
    lea rdi, [fs_names + rdx]
    mov rsi, r12
    mov ecx, FS_NAME_LEN - 1
    cld
.copy_name:
    test ecx, ecx
    jz .name_done
    lodsb
    stosb
    test al, al
    jz .name_done
    dec ecx
    jmp .copy_name
.name_done:
    mov byte [rdi], 0
    mov rdx, rbx
    shl rdx, 12
    lea rdi, [fs_data + rdx]
    mov rsi, r13
    mov rcx, r14
    rep movsb
    lea rdx, [fs_sizes]
    mov [rdx + rbx * 8], r14
    xor eax, eax
    jmp .write_done
.write_fail:
    mov eax, -1
.write_done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

fs_read:
    push rbx
    push r12
    push r13
    mov r12, rdi               ; filename
    mov r13, rsi               ; output buffer
    call fat32_is_mounted
    test eax, eax
    jz .read_ramfs
    mov rdi, r12
    mov rsi, r13
    call fat32_read_file
    cmp rax, -1
    jne .read_done
.read_ramfs:
    mov rdi, r12
    call fs_find
    cmp eax, -1
    je .read_fail
    mov ebx, eax
    mov rax, [fs_sizes + rbx * 8]
    cmp rax, FS_DATA_LEN
    ja .read_fail
    mov rdx, rbx
    shl rdx, 12
    lea rsi, [fs_data + rdx]
    mov rdi, r13
    mov rcx, [fs_sizes + rbx * 8]
    cld
    rep movsb
    mov rax, [fs_sizes + rbx * 8]
    jmp .read_done
.read_fail:
    mov rax, -1
.read_done:
    pop r13
    pop r12
    pop rbx
    ret

fs_find:
    push rbx
    push rcx
    push rdx
    push rsi
    mov rbx, rdi
    xor ecx, ecx
.slot_loop:
    cmp ecx, FS_MAX_FILES
    jae .not_found
    lea rdx, [fs_used]
    cmp byte [rdx + rcx], 1
    jne .next_slot
    mov rdx, rcx
    shl rdx, 5
    lea rdx, [fs_names + rdx]
    mov rsi, rbx
.compare_name:
    mov al, [rsi]
    cmp al, [rdx]
    jne .next_slot
    test al, al
    jz .found
    inc rsi
    inc rdx
    jmp .compare_name
.next_slot:
    inc ecx
    jmp .slot_loop
.found:
    mov eax, ecx
    jmp .find_done
.not_found:
    mov eax, -1
.find_done:
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

fs_list:
    push rbx
    call fat32_is_mounted
    test eax, eax
    jz .list_ram
    lea rdi, [msg_usb_files]
    call screen_print
    call fat32_list
.list_ram:
    xor ebx, ebx
.list_loop:
    cmp ebx, FS_MAX_FILES
    jae .list_done
    lea rdx, [fs_used]
    cmp byte [rdx + rbx], 1
    jne .list_next
    mov rdx, rbx
    shl rdx, 5
    lea rdi, [fs_names + rdx]
    call screen_print
    mov al, 10
    call screen_putc
.list_next:
    inc ebx
    jmp .list_loop
.list_done:
    pop rbx
    ret

fs_cat:
    push r12
    mov r12, rdi
    lea rsi, [fs_temp]
    mov rdi, r12
    call fs_read
    cmp rax, -1
    je .cat_missing
    mov byte [fs_temp + rax], 0
    lea rdi, [fs_temp]
    call screen_print
    mov al, 10
    call screen_putc
    jmp .cat_done
.cat_missing:
    lea rdi, [msg_file_missing]
    call screen_print
.cat_done:
    pop r12
    ret

section .rodata
msg_file_missing: db 'File not found.',10,0
msg_usb_files: db 'USB FAT32 root files:',10,0
section .bss
align 16
fs_used: resb FS_MAX_FILES
fs_names: resb FS_MAX_FILES * FS_NAME_LEN
fs_sizes: resq FS_MAX_FILES
fs_data: resb FS_MAX_FILES * FS_DATA_LEN
fs_temp: resb FS_DATA_LEN + 1
