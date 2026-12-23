BITS 64
default rel
section .text
 global kernel_main
 extern screen_clear
 extern screen_print
 extern memory_init
 extern fs_init
 extern keyboard_init
 extern interrupts_init
 extern shell_run
%ifdef ASMP_NASM_AUTOTEST
 extern nasm_vm_selftest
%endif
%ifdef ASMP_USB_AUTOTEST
 extern usb_init
 extern usb_report
%endif

kernel_main:
    sub rsp, 8                 ; align stack before nested calls
    cli
    call screen_clear
    call memory_init
    call fs_init
    call keyboard_init
    lea rdi, [msg_banner]
    call screen_print
    lea rdi, [msg_boot_info]
    call screen_print
    call interrupts_init
    sti
%ifdef ASMP_NASM_AUTOTEST
    call nasm_vm_selftest
%endif
%ifdef ASMP_USB_AUTOTEST
    call usb_init
    call usb_report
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
    db 'Assembly Programming OS - x86_64 prototype',10
    db 'Kernel: NASM | Shell: help | Files: USB FAT32 + temporary RAMFS',10
    db 'Type help to begin.',10,10,0
