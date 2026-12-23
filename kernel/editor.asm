BITS 64
default rel
%define EDIT_CAPACITY 4096

section .text
 global editor_open
 extern keyboard_getchar
 extern screen_clear
 extern screen_print
 extern screen_putc
 extern fs_read
 extern fs_write
 extern nasm_compile_run
extern fat32_is_mounted

editor_open:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    test rdi, rdi
    jz .editor_done
    cmp byte [rdi], 0
    je .editor_done

    mov r12, rdi
    lea rdi, [editor_filename]
    mov rsi, r12
    xor ecx, ecx
.copy_filename:
    cmp ecx, 31
    jae .filename_done
    mov al, [rsi + rcx]
    test al, al
    jz .filename_done
    mov [rdi + rcx], al
    inc ecx
    jmp .copy_filename
.filename_done:
    mov byte [rdi + rcx], 0

    lea rdi, [editor_filename]
    lea rsi, [editor_buffer]
    call fs_read
    cmp rax, -1
    je .new_file
    mov r13, rax
    jmp .loaded_file
.new_file:
    xor r13d, r13d
.loaded_file:
    mov byte [editor_buffer + r13], 0
    call editor_draw_header
    lea rdi, [editor_buffer]
    call screen_print

.editor_loop:
    call keyboard_getchar
    cmp al, 0xF2
    je .save_file
    cmp al, 0xF5
    je .run_file
    cmp al, 27
    je .editor_exit
    cmp al, 8
    je .backspace
    cmp al, 10
    je .newline
    cmp al, 32
    jb .editor_loop
    cmp al, 126
    ja .editor_loop
    cmp r13, EDIT_CAPACITY - 1
    jae .editor_loop
    lea rbx, [editor_buffer]
    mov [rbx + r13], al
    inc r13
    mov byte [rbx + r13], 0
    call screen_putc
    jmp .editor_loop
.backspace:
    test r13, r13
    jz .editor_loop
    dec r13
    mov byte [editor_buffer + r13], 0
    mov al, 8
    call screen_putc
    jmp .editor_loop
.newline:
    cmp r13, EDIT_CAPACITY - 1
    jae .editor_loop
    mov byte [editor_buffer + r13], 10
    inc r13
    mov byte [editor_buffer + r13], 0
    mov al, 10
    call screen_putc
    jmp .editor_loop
.save_file:
    lea rdi, [editor_filename]
    lea rsi, [editor_buffer]
    mov rdx, r13
    call fs_write
    test eax, eax
    jnz .save_failed
    call fat32_is_mounted
    test eax, eax
    jz .saved_ramfs
    lea rdi, [msg_saved_usb]
    call screen_print
    jmp .editor_loop
.saved_ramfs:
    lea rdi, [msg_saved]
    call screen_print
    jmp .editor_loop
.save_failed:
    lea rdi, [msg_save_failed]
    call screen_print
    jmp .editor_loop
.run_file:
    lea rdi, [editor_buffer]
    call nasm_compile_run
    jmp .editor_loop
.editor_exit:
.editor_done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

editor_draw_header:
    sub rsp, 8
    call screen_clear
    lea rdi, [msg_editor_title]
    call screen_print
    lea rdi, [msg_editor_keys]
    call screen_print
    add rsp, 8
    ret

section .rodata
msg_editor_title: db 'ASMP Editor  |  ',0
msg_editor_keys: db 'F2 Save  F5 NASM Assemble+Run  ESC Exit',10,'----------------------------------------',10,0
msg_saved: db 10,'[Saved in temporary RAMFS]',10,0
msg_saved_usb: db 10,'[Saved to USB FAT32]',10,0
msg_save_failed: db 10,'[Save failed: disk full, invalid 8.3 name, or I/O error]',10,0
section .bss
align 16
editor_filename: resb 32
editor_buffer: resb EDIT_CAPACITY + 1
