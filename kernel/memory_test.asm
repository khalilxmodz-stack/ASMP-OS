BITS 64
default rel

section .text
global memory_selftest
extern alloc_page
extern free_page
extern kmalloc
extern kfree
extern vm_map_page
extern vm_unmap_page
extern vm_translate
extern pmm_get_free_page_count
extern screen_print
extern screen_print_hex64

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
    jz near .test_failed
    mov r12, rax
    test r12, 0xFFF
    jnz near .test_failed
    cmp qword [r12], 0
    jne near .test_failed

    call alloc_page
    test rax, rax
    jz near .test_failed
    mov r13, rax
    cmp r12, r13
    je near .test_failed
    test r13, 0xFFF
    jnz near .test_failed

    mov qword [r12], 0x41534D50
    mov qword [r13], 0x4D454D32
    cmp qword [r12], 0x41534D50
    jne near .test_failed
    cmp qword [r13], 0x4D454D32
    jne near .test_failed

    ; A normal free must succeed; a second free of the same page must fail.
    mov rdi, r12
    call free_page
    cmp eax, 1
    jne near .test_failed
    mov rdi, r12
    call free_page
    test eax, eax
    jnz near .test_failed
    mov rdi, r13
    call free_page
    cmp eax, 1
    jne near .test_failed

    ; Verify the page-backed heap returns a real, aligned allocation.
    mov edi, 257
    call kmalloc
    test rax, rax
    jz near .test_failed
    test rax, 0xF
    jnz near .test_failed
    mov qword [rax], 0x48454150
    cmp qword [rax], 0x48454150
    jne near .test_failed
    mov r14, rax
    mov rdi, r14
    call kfree
    cmp eax, 1
    jne near .test_failed
    mov rdi, r14
    call kfree
    test eax, eax
    jnz near .test_failed
    mov edi, 257
    call kmalloc
    cmp rax, r14
    jne near .test_failed
    mov rdi, rax
    call kfree
    cmp eax, 1
    jne near .test_failed
    lea rdi, [msg_kfree_pass]
    call screen_print

    ; Exercise a real 4 KiB mapping in a previously unused 192 GiB VA window.
    call alloc_page
    test rax, rax
    jz near .test_failed
    mov r14, rax
    mov rdi, 0x0000003000000000
    mov rsi, r14
    mov rdx, 0x8000000000000003
    call vm_map_page
    test eax, eax
    jnz near .vm_map_failed
    lea rdi, [msg_vm_map_pass]
    call screen_print
    mov rdi, 0x0000003000000000
    call vm_translate
    mov r12, rax
    lea rdi, [msg_vm_actual]
    call screen_print
    mov rax, r12
    call screen_print_hex64
    lea rdi, [msg_vm_expected]
    call screen_print
    mov rax, r14
    call screen_print_hex64
    mov rax, r12
    cmp rax, r14
    jne near .vm_translate_failed
    lea rdi, [msg_vm_translate_pass]
    call screen_print
    mov rdi, 0x0000003000000000
    call vm_unmap_page
    cmp rax, r14
    jne near .vm_unmap_failed
    lea rdi, [msg_vm_unmap_pass]
    call screen_print
    mov rdi, 0x0000003000000000
    call vm_translate
    test rax, rax
    jnz near .vm_stale_mapping
    mov rdi, r14
    call free_page
    cmp eax, 1
    jne near .test_failed
    lea rdi, [msg_vm_pass]
    call screen_print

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
    jz near .exhaust_complete
    mov [rax], r12
    mov r12, rax
    inc r13
    jmp .exhaust_loop

.exhaust_complete:
    test r13, r13
    jz near .test_failed
    ; The allocator must return NULL after all available frames are consumed.
    call alloc_page
    test rax, rax
    jnz near .test_failed

    ; Return every frame and verify the free-page count is restored.
.reclaim_loop:
    test r12, r12
    jz near .reclaim_done
    mov r14, [r12]
    mov rdi, r12
    call free_page
    cmp eax, 1
    jne near .test_failed
    mov r12, r14
    dec r13
    jmp .reclaim_loop

.reclaim_done:
    test r13, r13
    jnz near .test_failed
    call pmm_get_free_page_count
    cmp rax, r15
    jne near .test_failed
    lea rdi, [msg_exhaust_pass]
    call screen_print
    xor eax, eax
    jmp .test_done

.vm_map_failed:
    lea rdi, [msg_vm_map_failed]
    call screen_print
    jmp .test_failed
.vm_translate_failed:
    lea rdi, [msg_vm_translate_failed]
    call screen_print
    jmp .test_failed
.vm_unmap_failed:
    lea rdi, [msg_vm_unmap_failed]
    call screen_print
    jmp .test_failed
.vm_stale_mapping:
    lea rdi, [msg_vm_stale_failed]
    call screen_print
    jmp .test_failed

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
msg_kfree_pass: db 'MEMTEST: kfree reuse/coalesce/double-free passed.',10,0
msg_vm_pass: db 'VMTEST: 4 KiB map/translate/unmap passed.',10,0
msg_vm_map_pass: db 'VMTEST: map passed.',10,0
msg_vm_translate_pass: db 'VMTEST: translate passed.',10,0
msg_vm_actual: db 'VMTEST actual physical: ',0
msg_vm_expected: db ' expected: ',0
msg_vm_unmap_pass: db 'VMTEST: unmap passed.',10,0
msg_vm_map_failed: db 'VMTEST: map failed.',10,0
msg_vm_translate_failed: db 'VMTEST: translation mismatch.',10,0
msg_vm_unmap_failed: db 'VMTEST: unmap mismatch.',10,0
msg_vm_stale_failed: db 'VMTEST: stale mapping after unmap.',10,0
msg_exhaust_pass: db 'MEMTEST: exhaustion/recovery passed.',10,0
msg_test_failed: db 'MEMTEST: FAILED.',10,0
