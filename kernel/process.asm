BITS 64
default rel

%define TASK_LIMIT       8
%define TASK_SIZE        40
%define TASK_FREE        0
%define TASK_READY       1
%define TASK_RUNNING     2
%define TASK_EXITED      3

%define USER_CODE_VA     0x0000004000000000
%define USER_STACK_VA    0x0000004000003000
%define USER_STACK_TOP   0x0000004000003FF8

section .text
global process_manager_init
global process_scheduler_selftest
global process_user_selftest
global process_int80_stub

extern alloc_page
extern screen_print
extern screen_putc
extern vm_create_address_space
extern vm_map_page_in_space

; Task layout:
; +0 saved RSP, +8 entry, +16 argument, +24 stack page,
; +32 state (dword), +36 PID (dword).

process_manager_init:
    lea rdi, [task_table]
    xor eax, eax
    mov ecx, TASK_LIMIT * TASK_SIZE
    cld
    rep stosb
    mov qword [scheduler_current_task], -1
    mov qword [scheduler_kernel_rsp], 0
    mov dword [scheduler_next_pid], 1
    mov qword [worker_a_count], 0
    mov qword [worker_b_count], 0
    mov qword [process_user_exit_code], -1
    mov byte [process_user_state], TASK_FREE
    ret

; RDI=entry point, RSI=argument. Returns PID, or zero on failure.
task_create:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    xor r14d, r14d

.find_slot:
    cmp r14d, TASK_LIMIT
    jae .create_failed
    mov eax, r14d
    imul rax, TASK_SIZE
    lea rbx, [task_table + rax]
    cmp dword [rbx + 32], TASK_FREE
    je .slot_found
    inc r14d
    jmp .find_slot

.slot_found:
    call alloc_page
    test rax, rax
    jz .create_failed
    mov r15, rax

    ; Initial context: r15, r14, r13, r12, rbx, rbp, return address.
    lea rax, [r15 + 4096]
    and rax, -16
    sub rax, 64
    mov [rbx + 0], rax
    mov qword [rax + 0], 0
    mov qword [rax + 8], 0
    mov qword [rax + 16], 0
    mov qword [rax + 24], 0
    mov qword [rax + 32], 0
    mov qword [rax + 40], 0
    lea rcx, [task_trampoline]
    mov [rax + 48], rcx

    mov [rbx + 8], r12
    mov [rbx + 16], r13
    mov [rbx + 24], r15
    mov dword [rbx + 32], TASK_READY
    mov eax, [scheduler_next_pid]
    mov [rbx + 36], eax
    inc dword [scheduler_next_pid]
    jmp .create_done

.create_failed:
    xor eax, eax
.create_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

task_trampoline:
    sub rsp, 8
    mov rax, [scheduler_current_task]
    imul rax, TASK_SIZE
    lea rbx, [task_table + rax]
    mov rdi, [rbx + 16]
    mov rax, [rbx + 8]
    call rax
    add rsp, 8
    jmp task_exit_current

task_exit_current:
    mov rax, [scheduler_current_task]
    imul rax, TASK_SIZE
    lea rbx, [task_table + rax]
    mov dword [rbx + 32], TASK_EXITED
    sub rsp, 8
    call scheduler_yield
.halt_after_exit:
    cli
    hlt
    jmp .halt_after_exit

scheduler_yield:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, [scheduler_current_task]
    cmp r12, -1
    je .start_from_kernel

    ; Only a currently-running task becomes READY when it yields.
    mov rax, r12
    imul rax, TASK_SIZE
    lea rbx, [task_table + rax]
    cmp dword [rbx + 32], TASK_EXITED
    je .current_state_ready
    mov dword [rbx + 32], TASK_READY
.current_state_ready:
    lea r13d, [r12d + 1]
    jmp .search_ready

.start_from_kernel:
    xor r13d, r13d

.search_ready:
    mov r14d, r13d
    xor r15d, r15d
.find_ready:
    cmp r14d, TASK_LIMIT
    jb .ready_index
    xor r14d, r14d
.ready_index:
    mov eax, r14d
    imul rax, TASK_SIZE
    lea rbx, [task_table + rax]
    cmp dword [rbx + 32], TASK_READY
    je .next_task_found
    inc r14d
    inc r15d
    cmp r15d, TASK_LIMIT
    jb .find_ready

    ; No READY task remains: switch back to the kernel continuation.
    cmp r12, -1
    je .yield_done
    mov rax, r12
    imul rax, TASK_SIZE
    lea rdi, [task_table + rax]
    mov rsi, [scheduler_kernel_rsp]
    mov qword [scheduler_current_task], -1
    call process_context_switch
    jmp .yield_done

.next_task_found:
    ; If the current task is the only READY task, it can continue in place.
    ; Avoid saving and restoring the same stack through stale RSP values.
    cmp r12, -1
    je .switch_to_new_task
    cmp r14, r12
    jne .switch_to_new_task
    mov dword [rbx + 32], TASK_RUNNING
    jmp .yield_done

.switch_to_new_task:
    mov dword [rbx + 32], TASK_RUNNING
    mov [scheduler_current_task], r14
    mov rax, r14
    imul rax, TASK_SIZE
    lea rsi, [task_table + rax]
    mov rsi, [rsi + 0]

    cmp r12, -1
    jne .save_old_task
    lea rdi, [scheduler_kernel_rsp]
    jmp .switch_context
.save_old_task:
    mov rax, r12
    imul rax, TASK_SIZE
    lea rdi, [task_table + rax]

.switch_context:
    call process_context_switch

.yield_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; RDI=storage for old RSP, RSI=new RSP.
process_context_switch:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov [rdi], rsp
    mov rsp, rsi
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

scheduler_run:
    sub rsp, 8
    mov qword [scheduler_current_task], -1
    call scheduler_yield
    add rsp, 8
    ret

task_worker_a:
    push r12
    mov r12d, 5
.worker_a_loop:
    inc qword [worker_a_count]
    call scheduler_yield
    dec r12d
    jnz .worker_a_loop
    pop r12
    ret

task_worker_b:
    push r12
    mov r12d, 5
.worker_b_loop:
    inc qword [worker_b_count]
    call scheduler_yield
    dec r12d
    jnz .worker_b_loop
    pop r12
    ret

process_scheduler_selftest:
    push rbx
    push r12
    push r13
    push r14
    push r15

    lea rdi, [task_worker_a]
    xor esi, esi
    call task_create
    test eax, eax
    jz .scheduler_test_failed

    lea rdi, [task_worker_b]
    xor esi, esi
    call task_create
    test eax, eax
    jz .scheduler_test_failed

    call scheduler_run
    cmp qword [worker_a_count], 5
    jne .scheduler_test_failed
    cmp qword [worker_b_count], 5
    jne .scheduler_test_failed

    lea rdi, [msg_scheduler_pass]
    call screen_print
    xor eax, eax
    jmp .scheduler_test_done

.scheduler_test_failed:
    lea rdi, [msg_scheduler_failed]
    call screen_print
    mov eax, -1
.scheduler_test_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Ring 3 process self-test: write('U') followed by exit(42).
process_user_selftest:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov qword [process_user_exit_code], -1
    mov byte [process_user_state], TASK_READY

    call vm_create_address_space
    test rax, rax
    jz .user_test_failed
    mov r12, rax

    call alloc_page
    test rax, rax
    jz .user_test_failed
    mov r13, rax

    call alloc_page
    test rax, rax
    jz .user_test_failed
    mov r14, rax

    ; mov eax,2 ; mov edi,'U' ; int 0x80 ; mov eax,1 ; mov edi,42 ; int 0x80
    mov byte [r13 + 0], 0xB8
    mov dword [r13 + 1], 2
    mov byte [r13 + 5], 0xBF
    mov dword [r13 + 6], 'U'
    mov byte [r13 + 10], 0xCD
    mov byte [r13 + 11], 0x80
    mov byte [r13 + 12], 0xB8
    mov dword [r13 + 13], 1
    mov byte [r13 + 17], 0xBF
    mov dword [r13 + 18], 42
    mov byte [r13 + 22], 0xCD
    mov byte [r13 + 23], 0x80
    mov byte [r13 + 24], 0x0F
    mov byte [r13 + 25], 0x0B

    ; User code is PRESENT|USER and executable (NX clear), but read-only.
    mov rdi, r12
    mov rsi, USER_CODE_VA
    mov rdx, r13
    mov rcx, 0x5
    call vm_map_page_in_space
    test eax, eax
    jnz .user_test_failed

    ; User stack is PRESENT|WRITE|USER|NX.
    mov rdi, r12
    mov rsi, USER_STACK_VA
    mov rdx, r14
    mov rcx, 0x8000000000000007
    call vm_map_page_in_space
    test eax, eax
    jnz .user_test_failed

    ; Switch to the private root; the kernel identity map remains supervisor.
    mov rax, cr3
    mov r15, rax
    mov cr3, r12
    mov rdi, USER_CODE_VA
    mov rsi, USER_STACK_TOP
    call process_enter_user

    ; The exit syscall returned to this saved continuation.
    mov cr3, r15
    cmp qword [process_user_exit_code], 42
    jne .user_test_failed
    cmp byte [process_user_state], TASK_EXITED
    jne .user_test_failed

    lea rdi, [msg_user_pass]
    call screen_print
    xor eax, eax
    jmp .user_test_done

.user_test_failed:
    lea rdi, [msg_user_failed]
    call screen_print
    mov eax, -1
.user_test_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; RDI=user entry VA, RSI=user stack top.
process_enter_user:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15

    mov [process_user_kernel_rsp], rsp
    lea rax, [process_user_resume]
    mov [process_user_kernel_resume], rax
    mov rax, cr3
    mov [process_user_kernel_cr3], rax

    mov rax, 0x2B
    push rax                    ; SS
    push rsi                    ; RSP
    mov rax, 0x202
    push rax                    ; RFLAGS
    mov rax, 0x33
    push rax                    ; CS
    push rdi                    ; RIP
    iretq

process_user_resume:
    mov rax, [process_user_kernel_cr3]
    mov cr3, rax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

process_int80_stub:
    cld
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    mov r12, rsp
    mov rdi, rsp
    and rsp, -16
    call process_syscall_dispatch
    mov rsp, r12

    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    iretq

; Saved-frame offsets: RDI=72, RAX=112.
; syscall 1=exit(status in RDI), syscall 2=write character in RDI.
process_syscall_dispatch:
    push r12
    mov r12, rdi
    mov rax, [r12 + 112]
    cmp eax, 1
    je .sys_exit
    cmp eax, 2
    je .sys_write

    mov qword [r12 + 112], -1
    pop r12
    ret

.sys_write:
    mov rax, [r12 + 72]
    call screen_putc
    mov qword [r12 + 112], 0
    pop r12
    ret

.sys_exit:
    mov rax, [r12 + 72]
    mov [process_user_exit_code], rax
    mov byte [process_user_state], TASK_EXITED
    mov rsp, [process_user_kernel_rsp]
    jmp [process_user_kernel_resume]

section .rodata
msg_scheduler_pass: db 'SCHED: two kernel tasks completed round-robin yields.',10,0
msg_scheduler_failed: db 'SCHED: cooperative task self-test failed.',10,0
msg_user_pass: db 10,'USER: Ring 3 syscall write/exit passed.',10,0
msg_user_failed: db 'USER: Ring 3/syscall self-test failed.',10,0

section .bss
alignb 16
task_table: resb TASK_LIMIT * TASK_SIZE
alignb 8
scheduler_current_task: resq 1
scheduler_kernel_rsp: resq 1
scheduler_next_pid: resd 1
worker_a_count: resq 1
worker_b_count: resq 1
process_user_exit_code: resq 1
process_user_state: resb 1
alignb 8
process_user_kernel_rsp: resq 1
process_user_kernel_resume: resq 1
process_user_kernel_cr3: resq 1
