BITS 64
default rel

%define KBD_QUEUE_SIZE 128
%define KEY_UP          0x80
%define KEY_DOWN        0x81
%define KEY_LEFT        0x82
%define KEY_RIGHT       0x83
%define KEY_HOME        0x84
%define KEY_END         0x85
%define KEY_DELETE      0x86

section .text
 global keyboard_init
 global keyboard_irq_push
 global keyboard_getchar

; Initialize a legacy 8042 controller and enable the first PS/2 keyboard port.
; Bounded waits prevent a missing controller from hanging kernel startup.
keyboard_init:
    push rbx
    mov byte [kbd_head], 0
    mov byte [kbd_tail], 0
    mov byte [kbd_shift], 0
    mov byte [kbd_caps], 0
    mov byte [kbd_ctrl], 0
    mov byte [kbd_alt], 0
    mov byte [kbd_extended], 0
    mov byte [last_scan_code], 0

    ; Disable first port.
    mov ecx, 0xFFFF
.kbd_wait_disable:
    in al, 0x64
    test al, 0x02
    jz near .kbd_disable_ready
    loop .kbd_wait_disable
.kbd_disable_ready:
    mov al, 0xAD
    out 0x64, al

    ; Ask the controller for its command byte.
    mov ecx, 0xFFFF
.kbd_wait_read_cmd:
    in al, 0x64
    test al, 0x02
    jz near .kbd_read_cmd_ready
    loop .kbd_wait_read_cmd
.kbd_read_cmd_ready:
    mov al, 0x20
    out 0x64, al

    mov ecx, 0xFFFF
.kbd_wait_cmd_data:
    in al, 0x64
    test al, 0x01
    jnz near .kbd_cmd_data_ready
    loop .kbd_wait_cmd_data
    jmp near .kbd_restore_port
.kbd_cmd_data_ready:
    in al, 0x60
    or al, 0x01             ; enable IRQ1
    and al, 0xEF            ; clear first-port clock-disable bit
    mov bl, al

    ; Write the modified command byte.
    mov ecx, 0xFFFF
.kbd_wait_write_cmd:
    in al, 0x64
    test al, 0x02
    jz near .kbd_write_cmd_ready
    loop .kbd_wait_write_cmd
.kbd_write_cmd_ready:
    mov al, 0x60
    out 0x64, al

    mov ecx, 0xFFFF
.kbd_wait_write_data:
    in al, 0x64
    test al, 0x02
    jz near .kbd_write_data_ready
    loop .kbd_wait_write_data
.kbd_write_data_ready:
    mov al, bl
    out 0x60, al

.kbd_restore_port:
    mov ecx, 0xFFFF
.kbd_wait_enable_port:
    in al, 0x64
    test al, 0x02
    jz near .kbd_enable_port_ready
    loop .kbd_wait_enable_port
.kbd_enable_port_ready:
    mov al, 0xAE
    out 0x64, al

    ; Enable keyboard scanning (ACK is safely ignored by the translator).
    mov ecx, 0xFFFF
.kbd_wait_enable_scan:
    in al, 0x64
    test al, 0x02
    jz near .kbd_enable_scan_ready
    loop .kbd_wait_enable_scan
.kbd_enable_scan_ready:
    mov al, 0xF4
    out 0x60, al

    pop rbx
    ret

; IRQ1 producer. The interrupt stub saves all other volatile registers.
keyboard_irq_push:
    push rbx
    in al, 0x60
    movzx ebx, byte [kbd_head]
    mov cl, bl
    inc cl
    and cl, KBD_QUEUE_SIZE - 1
    cmp cl, [kbd_tail]
    je near .kbd_queue_full
    lea rdx, [kbd_queue]
    mov [rdx + rbx], al
    mov [kbd_head], cl
.kbd_queue_full:
    pop rbx
    ret

; Return translated ASCII in AL, or special tokens:
; F1..F12 = F1h..FCh; arrows/Home/End/Delete = 80h..86h.
; Scan-code set 1 is assumed.
keyboard_getchar:
    push rbx
.kbd_get_wait:
    cli
    mov bl, [kbd_tail]
    cmp bl, [kbd_head]
    jne near .kbd_get_byte
    sti
    hlt
    jmp near .kbd_get_wait

.kbd_get_byte:
    movzx ebx, bl
    lea rdx, [kbd_queue]
    mov al, [rdx + rbx]
    mov [last_scan_code], al
    inc byte [kbd_tail]
    and byte [kbd_tail], KBD_QUEUE_SIZE - 1
    sti

    cmp al, 0xE0
    je near .kbd_extended_prefix

    cmp byte [kbd_extended], 0
    je near .kbd_normal_key
    mov byte [kbd_extended], 0
    test al, 0x80
    jnz near .kbd_get_wait
    cmp al, 0x48
    je near .kbd_key_up
    cmp al, 0x50
    je near .kbd_key_down
    cmp al, 0x4B
    je near .kbd_key_left
    cmp al, 0x4D
    je near .kbd_key_right
    cmp al, 0x47
    je near .kbd_key_home
    cmp al, 0x4F
    je near .kbd_key_end
    cmp al, 0x53
    je near .kbd_key_delete
    jmp near .kbd_get_wait

.kbd_normal_key:
    cmp al, 0x2A
    je near .kbd_shift_on
    cmp al, 0x36
    je near .kbd_shift_on
    cmp al, 0xAA
    je near .kbd_shift_off
    cmp al, 0xB6
    je near .kbd_shift_off
    cmp al, 0x1D
    je near .kbd_ctrl_on
    cmp al, 0x9D
    je near .kbd_ctrl_off
    cmp al, 0x38
    je near .kbd_alt_on
    cmp al, 0xB8
    je near .kbd_alt_off
    cmp al, 0x3A
    je near .kbd_caps_toggle

    test al, 0x80
    jnz near .kbd_get_wait

    ; F1-F10 scan codes 3Bh..44h, F11=57h, F12=58h.
    cmp al, 0x3B
    jb near .kbd_translate
    cmp al, 0x44
    ja near .kbd_check_f11
    sub al, 0x3B
    add al, 0xF1
    pop rbx
    ret
.kbd_check_f11:
    cmp al, 0x57
    je near .kbd_key_f11
    cmp al, 0x58
    je near .kbd_key_f12

.kbd_translate:
    movzx ebx, al
    lea rdx, [kbd_map]
    mov al, [rdx + rbx]
    test al, al
    jz near .kbd_get_wait

    ; Alphabetic case is Shift XOR Caps Lock.
    cmp al, 'a'
    jb near .kbd_punctuation
    cmp al, 'z'
    ja near .kbd_punctuation
    mov bl, [kbd_shift]
    xor bl, [kbd_caps]
    test bl, bl
    jz near .kbd_control_translate
    sub al, 32
    jmp near .kbd_control_translate

.kbd_punctuation:
    cmp byte [kbd_shift], 0
    je near .kbd_control_translate
    movzx ebx, byte [last_scan_code]
    lea rdx, [kbd_shift_map]
    mov al, [rdx + rbx]

.kbd_control_translate:
    cmp byte [kbd_ctrl], 0
    je near .kbd_return_ascii
    cmp al, 'a'
    jb near .kbd_control_upper
    cmp al, 'z'
    ja near .kbd_return_ascii
    sub al, 'a' - 1
    jmp near .kbd_return_ascii
.kbd_control_upper:
    cmp al, 'A'
    jb near .kbd_return_ascii
    cmp al, 'Z'
    ja near .kbd_return_ascii
    sub al, 'A' - 1

.kbd_return_ascii:
    pop rbx
    ret

.kbd_extended_prefix:
    mov byte [kbd_extended], 1
    jmp near .kbd_get_wait
.kbd_shift_on:
    mov byte [kbd_shift], 1
    jmp near .kbd_get_wait
.kbd_shift_off:
    mov byte [kbd_shift], 0
    jmp near .kbd_get_wait
.kbd_ctrl_on:
    mov byte [kbd_ctrl], 1
    jmp near .kbd_get_wait
.kbd_ctrl_off:
    mov byte [kbd_ctrl], 0
    jmp near .kbd_get_wait
.kbd_alt_on:
    mov byte [kbd_alt], 1
    jmp near .kbd_get_wait
.kbd_alt_off:
    mov byte [kbd_alt], 0
    jmp near .kbd_get_wait
.kbd_caps_toggle:
    xor byte [kbd_caps], 1
    jmp near .kbd_get_wait
.kbd_key_up:     mov al, KEY_UP
                 pop rbx
                 ret
.kbd_key_down:   mov al, KEY_DOWN
                 pop rbx
                 ret
.kbd_key_left:   mov al, KEY_LEFT
                 pop rbx
                 ret
.kbd_key_right:  mov al, KEY_RIGHT
                 pop rbx
                 ret
.kbd_key_home:   mov al, KEY_HOME
                 pop rbx
                 ret
.kbd_key_end:    mov al, KEY_END
                 pop rbx
                 ret
.kbd_key_delete: mov al, KEY_DELETE
                 pop rbx
                 ret
.kbd_key_f11:    mov al, 0xFB
                 pop rbx
                 ret
.kbd_key_f12:    mov al, 0xFC
                 pop rbx
                 ret

section .rodata
kbd_map:
    db 0,27,'1','2','3','4','5','6','7','8','9','0','-','=',8,9
    db 'q','w','e','r','t','y','u','i','o','p','[',']',10,0,'a','s'
    db 'd','f','g','h','j','k','l',';',0x27,'`',0,0x5C,'z','x','c','v'
    db 'b','n','m',',','.','/',0,'*',0,' ',0
    times 128-($-kbd_map) db 0

kbd_shift_map:
    db 0,27,'!','@','#','$','%','^','&','*','(',')','_','+',8,9
    db 'Q','W','E','R','T','Y','U','I','O','P','{','}',10,0,'A','S'
    db 'D','F','G','H','J','K','L',':',0x22,'~',0,'|','Z','X','C','V'
    db 'B','N','M','<','>','?',0,'*',0,' ',0
    times 128-($-kbd_shift_map) db 0

section .bss
align 16
kbd_head:       resb 1
kbd_tail:       resb 1
kbd_shift:      resb 1
kbd_caps:       resb 1
kbd_ctrl:       resb 1
kbd_alt:        resb 1
kbd_extended:   resb 1
last_scan_code: resb 1
kbd_queue:      resb KBD_QUEUE_SIZE
