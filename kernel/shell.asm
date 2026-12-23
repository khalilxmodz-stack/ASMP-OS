BITS 64
default rel
section .text
 global shell_run
 extern keyboard_getchar
 extern screen_print
 extern screen_putc
 extern screen_clear
 extern fs_list
 extern fs_cat
 extern fs_read
 extern editor_open
 extern nasm_compile_run
 extern usb_init
 extern usb_report

shell_run:
    sub rsp, 8
.shell_prompt:
    lea rdi, [msg_prompt]
    call screen_print
    lea rdi, [shell_input]
    mov esi, 128
    call shell_read_line
    lea rdi, [shell_input]
    call shell_process_command
    jmp .shell_prompt

shell_read_line:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
    mov r14, rsi
    xor r13d, r13d
.read_loop:
    call keyboard_getchar
    cmp al, 10
    je .read_done
    cmp al, 8
    je .read_backspace
    cmp al, 32
    jb .read_loop
    cmp al, 126
    ja .read_loop
    lea rbx, [r13 + 1]
    cmp rbx, r14
    jae .read_loop
    mov [r12 + r13], al
    inc r13
    call screen_putc
    jmp .read_loop
.read_backspace:
    test r13, r13
    jz .read_loop
    dec r13
    mov al, 8
    call screen_putc
    jmp .read_loop
.read_done:
    mov byte [r12 + r13], 0
    mov al, 10
    call screen_putc
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

shell_process_command:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
.skip_leading:
    cmp byte [r12], ' '
    jne .start_token
    inc r12
    jmp .skip_leading
.start_token:
    cmp byte [r12], 0
    je .command_done
    mov r13, r12
.scan_token:
    mov al, [r12]
    test al, al
    jz .no_argument
    cmp al, ' '
    je .token_end
    inc r12
    jmp .scan_token
.token_end:
    mov byte [r12], 0
    inc r12
.skip_argument_spaces:
    cmp byte [r12], ' '
    jne .argument_ready
    inc r12
    jmp .skip_argument_spaces
.no_argument:
.argument_ready:
    mov [shell_arg_pointer], r12

    mov rdi, r13
    lea rsi, [cmd_help]
    call shell_streq
    test eax, eax
    jnz .do_help
    mov rdi, r13
    lea rsi, [cmd_clear]
    call shell_streq
    test eax, eax
    jnz .do_clear
    mov rdi, r13
    lea rsi, [cmd_ls]
    call shell_streq
    test eax, eax
    jnz .do_ls
    mov rdi, r13
    lea rsi, [cmd_cat]
    call shell_streq
    test eax, eax
    jnz .do_cat
    mov rdi, r13
    lea rsi, [cmd_edit]
    call shell_streq
    test eax, eax
    jnz .do_edit
    mov rdi, r13
    lea rsi, [cmd_run]
    call shell_streq
    test eax, eax
    jnz .do_run
    mov rdi, r13
    lea rsi, [cmd_usb]
    call shell_streq
    test eax, eax
    jnz .do_usb
    mov rdi, r13
    lea rsi, [cmd_about]
    call shell_streq
    test eax, eax
    jnz .do_about
    lea rdi, [msg_unknown]
    call screen_print
    jmp .command_done
.do_help:
    lea rdi, [msg_help]
    call screen_print
    jmp .command_done
.do_clear:
    call screen_clear
    jmp .command_done
.do_ls:
    call fs_list
    jmp .command_done
.do_cat:
    mov rdi, [shell_arg_pointer]
    cmp byte [rdi], 0
    jne .cat_arg_ok
    lea rdi, [msg_usage_cat]
    call screen_print
    jmp .command_done
.cat_arg_ok:
    call fs_cat
    jmp .command_done
.do_edit:
    mov rdi, [shell_arg_pointer]
    cmp byte [rdi], 0
    jne .edit_arg_ok
    lea rdi, [msg_usage_edit]
    call screen_print
    jmp .command_done
.edit_arg_ok:
    call editor_open
    jmp .command_done
.do_run:
    mov rdi, [shell_arg_pointer]
    cmp byte [rdi], 0
    jne .run_arg_ok
    lea rdi, [msg_usage_run]
    call screen_print
    jmp .command_done
.run_arg_ok:
    lea rsi, [shell_program_buffer]
    call fs_read
    cmp rax, -1
    je .run_missing
    mov byte [shell_program_buffer + rax], 0
    lea rdi, [shell_program_buffer]
    call nasm_compile_run
    jmp .command_done
.run_missing:
    lea rdi, [msg_file_missing]
    call screen_print
    jmp .command_done
.do_usb:
    call usb_init
    call usb_report
    jmp .command_done
.do_about:
    lea rdi, [msg_about]
    call screen_print
.command_done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

shell_streq:
.compare:
    mov al, [rdi]
    cmp al, [rsi]
    jne .not_equal
    test al, al
    jz .equal
    inc rdi
    inc rsi
    jmp .compare
.equal:
    mov eax, 1
    ret
.not_equal:
    xor eax, eax
    ret

section .rodata
msg_prompt: db 'ASMP> ',0
cmd_help: db 'help',0
cmd_clear: db 'clear',0
cmd_ls: db 'ls',0
cmd_cat: db 'cat',0
cmd_edit: db 'edit',0
cmd_run: db 'run',0
cmd_usb: db 'usb',0
cmd_about: db 'about',0
msg_help:
    db 'Commands:',10
    db '  help          show this help',10
    db '  clear         clear the screen',10
    db '  ls            list USB FAT32 and RAM files',10
    db '  cat NAME      print a file',10
    db '  edit NAME     open ASMP Editor',10
    db '  run NAME      assemble and run supported NASM subset',10
    db '  usb           scan and initialize USB host controllers',10
    db '  about         system information',10
    db 'Editor: F2 saves to USB FAT32 when mounted (else RAMFS); F5 runs NASM subset.',10,0
msg_unknown: db 'Unknown command. Type help.',10,0
msg_usage_cat: db 'Usage: cat NAME',10,0
msg_usage_edit: db 'Usage: edit NAME',10,0
msg_usage_run: db 'Usage: run NAME',10,0
msg_file_missing: db 'File not found.',10,0
msg_about:
    db 'ASMP-OS x86_64 / NASM kernel prototype',10
    db 'USB EHCI block disk + FAT32 root file read/write; RAMFS remains fallback.',10,0
section .bss
align 16
shell_input: resb 128
shell_program_buffer: resb 4097
shell_arg_pointer: resq 1
