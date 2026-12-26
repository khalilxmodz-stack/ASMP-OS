BITS 64
default rel
section .text
 global kernel_main
 extern screen_clear
 extern screen_print
 extern memory_init
extern vm_init
extern process_manager_init
extern process_scheduler_selftest
extern process_user_selftest
 extern fs_init
 extern keyboard_init
 extern interrupts_init
 extern shell_run
%ifdef ASMP_MEMORY_AUTOTEST
 extern memory_selftest
%endif
%ifdef ASMP_NASM_AUTOTEST
 extern nasm_vm_selftest
%endif
%ifdef ASMP_USB_AUTOTEST
 extern usb_init
 extern usb_report
%endif

kernel_main:
    push r12
    push r13
    sub rsp, 8                 ; keep 16-byte alignment before calls
    mov r12, rdi               ; Multiboot2 magic
    mov r13, rsi               ; Multiboot2 information structure
    cli
    call screen_clear

    mov rdi, r12
    mov rsi, r13
    call memory_init
    call vm_init
    call process_manager_init
    call process_scheduler_selftest
%ifdef ASMP_MEMORY_AUTOTEST
    call memory_selftest
%endif

    call fs_init
    call keyboard_init
    lea rdi, [msg_banner]
    call screen_print
    lea rdi, [msg_boot_info]
    call screen_print
%ifdef ASMP_NASM_AUTOTEST
    lea rdi, [msg_nasm_test_start]
    call screen_print
    call nasm_vm_selftest
    lea rdi, [msg_nasm_test_done]
    call screen_print
%endif
    call interrupts_init
    sti
    call process_user_selftest
%ifdef ASMP_USB_AUTOTEST
    lea rdi, [msg_usb_test_start]
    call screen_print
    call usb_init
    call usb_report
    lea rdi, [msg_usb_test_done]
    call screen_print
%endif
    call shell_run
.hang:
    cli
    hlt
    jmp .hang

section .rodata
msg_banner:
    db '========================================',10
    db '               ASMP-OS',10
    db '========================================',10,10,0
msg_boot_info:
    db 'Assembly Programming OS - x86_64 text-mode kernel',10
    db 'Kernel: NASM | Shell: help | Files: USB FAT32 + temporary RAMFS',10
    db 'No graphical desktop or GUI is planned.',10
    db 'Type help to begin.',10,10,0
%ifdef ASMP_NASM_AUTOTEST
msg_nasm_test_start: db 'NASM SELFTEST: starting.',10,0
msg_nasm_test_done: db 'NASM SELFTEST: returned.',10,0
%endif
%ifdef ASMP_USB_AUTOTEST
msg_usb_test_start: db 'USB SELFTEST: starting.',10,0
msg_usb_test_done: db 'USB SELFTEST: returned.',10,0
%endif
