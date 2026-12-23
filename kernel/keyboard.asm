BITS 64
default rel
section .text
 global keyboard_init
 global keyboard_irq_push
 global keyboard_getchar

keyboard_init:
    mov byte [kbd_head], 0
    mov byte [kbd_tail], 0
    mov byte [kbd_shift], 0
    ret

keyboard_irq_push:
    push rbx
    in al, 0x60
    movzx ebx, byte [kbd_head]
    mov cl, bl
    inc cl
    and cl, 63
    cmp cl, [kbd_tail]
    je .drop
    lea rdx, [kbd_queue]
    mov [rdx + rbx], al
    mov [kbd_head], cl
.drop:
    pop rbx
    ret

keyboard_getchar:
    push rbx
.wait:
    cli
    mov al, [kbd_tail]
    cmp al, [kbd_head]
    je .empty
    movzx ebx, al
    lea rdx, [kbd_queue]
    mov al, [rdx + rbx]
    mov [last_scan_code], al
    inc byte [kbd_tail]
    and byte [kbd_tail], 63
    sti
    cmp al, 0x2A
    je .shift_on
    cmp al, 0x36
    je .shift_on
    cmp al, 0xAA
    je .shift_off
    cmp al, 0xB6
    je .shift_off
    test al, 0x80
    jnz .wait
    cmp al, 0x3B
    jb .translate
    cmp al, 0x44
    ja .translate
    add al, 0xB6
    jmp .return
.translate:
    movzx ebx, al
    cmp byte [kbd_shift], 0
    je .normal_map
    lea rdx, [kbd_shift_map]
    mov al, [rdx + rbx]
    jmp .return
.normal_map:
    lea rdx, [kbd_map]
    mov al, [rdx + rbx]
.return:
    pop rbx
    ret
.shift_on:
    mov byte [kbd_shift], 1
    jmp .wait
.shift_off:
    mov byte [kbd_shift], 0
    jmp .wait
.empty:
    sti
    pause
    jmp .wait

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
kbd_head: resb 1
kbd_tail: resb 1
kbd_shift: resb 1
kbd_queue: resb 64
