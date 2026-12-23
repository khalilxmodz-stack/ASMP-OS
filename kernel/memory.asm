BITS 64
default rel
section .text
 global memory_init
 global pmm_alloc_page
 global kmalloc

memory_init:
    mov qword [pmm_next_page], 0x01000000
    mov qword [pmm_limit], 0x02000000
    mov qword [heap_cursor], 0x02000000
    mov qword [heap_limit], 0x3F000000
    ret

pmm_alloc_page:
    mov rax, [pmm_next_page]
    lea rdx, [rax + 4096]
    cmp rdx, [pmm_limit]
    ja .failed
    mov [pmm_next_page], rdx
    push rdi
    push rcx
    mov rdi, rax
    xor eax, eax
    mov ecx, 512
    cld
    rep stosq
    mov rax, [pmm_next_page]
    sub rax, 4096
    pop rcx
    pop rdi
    ret
.failed:
    xor eax, eax
    ret

kmalloc:
    test rdi, rdi
    jz .alloc_failed
    mov rax, [heap_cursor]
    add rdi, 15
    and rdi, -16
    lea rdx, [rax + rdi]
    cmp rdx, [heap_limit]
    ja .alloc_failed
    mov [heap_cursor], rdx
    ret
.alloc_failed:
    xor eax, eax
    ret

section .bss
align 8
pmm_next_page: resq 1
pmm_limit: resq 1
heap_cursor: resq 1
heap_limit: resq 1
