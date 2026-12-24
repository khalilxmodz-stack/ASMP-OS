BITS 64
default rel

section .text
global memory_selftest
extern alloc_page
extern free_page
extern kmalloc
extern pmm_get_free_page_count
extern screen_print

; CI-only stress test. The exhaustion phase stores its free-list links inside
; the allocated pages, so the test needs no second large allocation buffer.
memory_selftest:
    push rbx
    push r12
    push r13
    push r14
    push r15

    ; Allocate two distinct, zeroed frames.
    call alloc_page
    test rax, rax
    jz .test_failed
    mov r12, rax
    test r12, 0xFFF
    jnz .test_failed
    cmp qword [r12], 0
    jne .test_failed

    call alloc_page
    test rax, rax
    jz .test_failed
    mov r13, rax
    cmp r12, r13
    je .test_failed
    test r13, 0xFFF
    jnz .test_failed

    mov qword [r12], 0x41534D50
    mov qword [r13], 0x4D454D32
    cmp qword [r12], 0x41534D50
    jne .test_failed
    cmp qword [r13], 0x4D454D32
    jne .test_failed

    ; A normal free must succeed; a second free of the same page must fail.
    mov rdi, r12
    call free_page
    cmp eax, 1
    jne .test_failed
    mov rdi, r12
    call free_page
    test eax, eax
    jnz .test_failed
    mov rdi, r13
    call free_page
    cmp eax, 1
    jne .test_failed

    ; Verify the page-backed heap returns a real, aligned allocation.
    mov edi, 257
    call kmalloc
    test rax, rax
    jz .test_failed
    test rax, 0xF
    jnz .test_failed
    mov qword [rax], 0x48454150
    cmp qword [rax], 0x48454150
    jne .test_failed

    lea rdi, [msg_basic_pass]
    call screen_print

    ; Exhaust every remaining free page. The first qword in each page links
    ; to the previously allocated frame. alloc_page() zeroes it first.
    call pmm_get_free_page_count
    mov r15, rax
    xor r12d, r12d                ; linked-list head
    xor r13d, r13d                ; allocated frame count
.exhaust_loop:
    call alloc_page
    test rax, rax
    jz .exhaust_complete
    mov [rax], r12
    mov r12, rax
    inc r13
    jmp .exhaust_loop

.exhaust_complete:
    test r13, r13
    jz .test_failed
    ; The allocator must return NULL after all available frames are consumed.
    call alloc_page
    test rax, rax
    jnz .test_failed

    ; Return every frame and verify the free-page count is restored.
.reclaim_loop:
    test r12, r12
    jz .reclaim_done
    mov r14, [r12]
    mov rdi, r12
    call free_page
    cmp eax, 1
    jne .test_failed
    mov r12, r14
    dec r13
    jmp .reclaim_loop

.reclaim_done:
    test r13, r13
    jnz .test_failed
    call pmm_get_free_page_count
    cmp rax, r15
    jne .test_failed
    lea rdi, [msg_exhaust_pass]
    call screen_print
    xor eax, eax
    jmp .test_done

.test_failed:
    lea rdi, [msg_test_failed]
    call screen_print
    mov eax, -1
.test_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

section .rodata
msg_basic_pass: db 'MEMTEST: alloc/free/double-free passed.',10,0
msg_exhaust_pass: db 'MEMTEST: exhaustion/recovery passed.',10,0
msg_test_failed: db 'MEMTEST: FAILED.',10,0
