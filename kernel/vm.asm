BITS 64
default rel

%define VM_PRESENT       0x001
%define VM_WRITE         0x002
%define VM_USER          0x004
%define VM_LARGE         0x080
%define VM_PAGE_SIZE     4096

section .text
global vm_init
global vm_map_page
global vm_map_page_in_space
global vm_unmap_page
global vm_translate
global vm_protect_range
global vm_create_address_space
global vm_nx_active

extern alloc_page
extern free_page
extern screen_print
extern pml4_table
extern pdpt_table
extern __multiboot_start, __multiboot_end
extern __text_start, __text_end
extern __rodata_start, __rodata_end
extern __data_start, __data_end
extern __bss_start, __bss_end

vm_init:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov byte [vm_nx_active], 0
    mov eax, 0x80000000
    cpuid
    cmp eax, 0x80000001
    jb .no_nx
    mov eax, 0x80000001
    cpuid
    bt edx, 20
    jnc .no_nx

    mov ecx, 0xC0000080
    rdmsr
    or eax, 1 << 11             ; EFER.NXE
    wrmsr
    mov byte [vm_nx_active], 1

.no_nx:
    ; CR0.WP makes supervisor writes respect read-only PTEs.
    mov rax, cr0
    or rax, 1 << 16
    mov cr0, rax

    ; Split every kernel section while the inherited large mappings are still
    ; executable. This prevents NX from being applied to the code currently
    ; executing during early VM initialization.
    lea rdi, [__multiboot_start]
    lea rsi, [__multiboot_end]
    call vm_prepare_range
    lea rdi, [__text_start]
    lea rsi, [__text_end]
    call vm_prepare_range
    lea rdi, [__rodata_start]
    lea rsi, [__rodata_end]
    call vm_prepare_range
    lea rdi, [__data_start]
    lea rsi, [__data_end]
    call vm_prepare_range
    lea rdi, [__bss_start]
    lea rsi, [__bss_end]
    call vm_prepare_range

    ; Mark only still-huge 2 MiB mappings NX. Split tables are protected below
    ; at the 4 KiB leaf level, so executable .text PTEs remain executable.
    cmp byte [vm_nx_active], 1
    jne .protect_sections
    lea rbx, [pdpt_table]
    xor r12d, r12d
.nx_pdpt_loop:
    mov rax, [rbx + r12 * 8]
    mov rdx, 0x000FFFFFFFFFF000
    and rax, rdx
    test rax, rax
    jz .nx_next_pdpt
    mov rdi, rax
    mov ecx, 512
.nx_pde_loop:
    test byte [rdi], 0x80
    jz .nx_skip_split_table
    bts qword [rdi], 63
.nx_skip_split_table:
    add rdi, 8
    loop .nx_pde_loop
.nx_next_pdpt:
    inc r12d
    cmp r12d, 4
    jb .nx_pdpt_loop

.protect_sections:
    lea rdi, [__multiboot_start]
    lea rsi, [__multiboot_end]
    mov rdx, 0x8000000000000000
    call vm_protect_range

    lea rdi, [__text_start]
    lea rsi, [__text_end]
    xor edx, edx                ; read-only + executable
    call vm_protect_range

    lea rdi, [__rodata_start]
    lea rsi, [__rodata_end]
    mov rdx, 0x8000000000000000 ; read-only + NX
    call vm_protect_range

    lea rdi, [__data_start]
    lea rsi, [__data_end]
    mov rdx, 0x8000000000000002 ; writable + NX
    call vm_protect_range

    lea rdi, [__bss_start]
    lea rsi, [__bss_end]
    mov rdx, 0x8000000000000002
    call vm_protect_range

    ; Flush cached huge-page translations after permission changes.
    mov rax, cr3
    mov cr3, rax

    cmp byte [vm_nx_active], 1
    jne .report_no_nx
    lea rdi, [msg_vm_nx]
    call screen_print
    jmp .done
.report_no_nx:
    lea rdi, [msg_vm_no_nx]
    call screen_print
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; RDI=PDE pointer. Split an existing 2 MiB leaf into 512 4 KiB PTEs.
vm_split_large_pde:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r13, rdi
    mov rbx, [r13]
    test rbx, VM_LARGE
    jz .already_split

    call alloc_page
    test rax, rax
    jz .split_failed
    mov r12, rax

    mov r14, rbx
    mov rax, 0x000FFFFFFFE00000
    and r14, rax

    mov r15, rbx
    mov rax, 0x800000000000017F
    and r15, rax
    test rbx, 0x1000
    jz .split_flags_ready
    or r15, 0x080               ; large-page PAT -> 4 KiB PAT
.split_flags_ready:
    xor ecx, ecx
.split_fill:
    mov rax, rcx
    shl rax, 12
    add rax, r14
    or rax, r15
    mov [r12 + rcx * 8], rax
    inc ecx
    cmp ecx, 512
    jb .split_fill

    mov rax, r12
    or rax, 7                   ; U/S upper levels; PTEs still control access
    mov [r13], rax
    mov rax, r12
    jmp .split_done

.already_split:
    mov rax, [r13]
    mov rdx, 0x000FFFFFFFFFF000
    and rax, rdx
    jmp .split_done
.split_failed:
    xor eax, eax
.split_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; RDI=VA, RSI=nonzero for user access. Returns pointer to its PTE or 0.
vm_ensure_pte:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi
    mov r13d, esi
    mov r15, 0x000FFFFFFFFFF000
    mov rax, r12
    shr rax, 48
    test rax, rax
    jnz .ensure_failed           ; low canonical half only

    mov rax, cr3
    and rax, r15

    ; PML4.
    mov rbx, r12
    shr rbx, 39
    and ebx, 0x1FF
    lea r14, [rax + rbx * 8]
    mov rax, [r14]
    test al, 1
    jnz .pml4_present
    call alloc_page
    test rax, rax
    jz .ensure_failed
    or rax, 3
    test r13d, 1
    jz .pml4_new_store
    or rax, 4
.pml4_new_store:
    mov [r14], rax
.pml4_present:
    or qword [r14], 3
    test r13d, 1
    jz .pml4_user_done
    or qword [r14], 4
.pml4_user_done:
    mov rax, [r14]
    and rax, r15

    ; PDPT. One-GiB large pages are not used by this bootstrap.
    mov rbx, r12
    shr rbx, 30
    and ebx, 0x1FF
    lea r14, [rax + rbx * 8]
    mov rax, [r14]
    test al, 1
    jnz .pdpt_present
    call alloc_page
    test rax, rax
    jz .ensure_failed
    or rax, 3
    test r13d, 1
    jz .pdpt_new_store
    or rax, 4
.pdpt_new_store:
    mov [r14], rax
.pdpt_present:
    test byte [r14], 0x80
    jnz .ensure_failed
    or qword [r14], 3
    test r13d, 1
    jz .pdpt_user_done
    or qword [r14], 4
.pdpt_user_done:
    mov rax, [r14]
    and rax, r15

    ; Page directory. Split an existing 2 MiB leaf when necessary.
    mov rbx, r12
    shr rbx, 21
    and ebx, 0x1FF
    lea r14, [rax + rbx * 8]
    mov rax, [r14]
    test al, 1
    jz .new_pt
    test al, 0x80
    jz .pde_is_table
    mov rdi, r14
    xor esi, esi
    call vm_split_large_pde
    test rax, rax
    jz .ensure_failed
    jmp .pde_ready
.pde_is_table:
    mov rax, [r14]
    and rax, r15
    jmp .pde_ready
.new_pt:
    call alloc_page
    test rax, rax
    jz .ensure_failed
    or rax, 3
    test r13d, 1
    jz .pt_new_store
    or rax, 4
.pt_new_store:
    mov [r14], rax
.pde_ready:
    or qword [r14], 3
    test r13d, 1
    jz .pde_user_done
    or qword [r14], 4
.pde_user_done:
    mov rax, [r14]
    and rax, r15

    mov rbx, r12
    shr rbx, 12
    and ebx, 0x1FF
    lea rax, [rax + rbx * 8]
    jmp .ensure_done

.ensure_failed:
    xor eax, eax
.ensure_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_map_page(RDI=VA, RSI=PA, RDX=PTE flags) -> EAX=0/-1.
vm_map_page:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    test r12, 0xFFF
    jnz .map_failed
    test r13, 0xFFF
    jnz .map_failed

    mov rdi, r12
    mov esi, r14d
    and esi, VM_USER
    shr esi, 2                 ; vm_ensure_pte expects 1 for user access
    call vm_ensure_pte
    test rax, rax
    jz .map_failed
    mov rbx, rax

    mov rax, r13
    mov rcx, 0x000FFFFFFFFFF000
    and rax, rcx
    mov rdx, r14
    mov rcx, 0x80000000000001FE
    and rdx, rcx
    cmp byte [vm_nx_active], 1
    je .map_flags_ready
    mov rcx, 0x7FFFFFFFFFFFFFFF
    and rdx, rcx
.map_flags_ready:
    or rax, rdx
    or rax, VM_PRESENT
    mov [rbx], rax
    invlpg [r12]
    xor eax, eax
    jmp .map_done
.map_failed:
    mov eax, -1
.map_done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_map_page_in_space(RDI=root, RSI=VA, RDX=PA, RCX=flags) -> EAX=0/-1.
; Temporarily activates the supplied address space while constructing its tables.
vm_map_page_in_space:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov rbx, cr3
    mov cr3, r12
    mov rdi, r13
    mov rsi, r14
    mov rdx, r15
    call vm_map_page
    mov cr3, rbx
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_unmap_page(RDI=VA) -> RAX=old physical page or 0. Does not free the frame.
vm_unmap_page:
    push rbx
    push r12
    sub rsp, 8
    mov r12, rdi
    test r12, 0xFFF
    jnz .unmap_failed
    mov rdi, r12
    xor esi, esi
    call vm_ensure_pte
    test rax, rax
    jz .unmap_failed
    mov rbx, rax
    mov rax, [rbx]
    test al, 1
    jz .unmap_failed
    mov rdx, 0x000FFFFFFFFFF000
    and rax, rdx
    mov qword [rbx], 0
    invlpg [r12]
    jmp .unmap_done
.unmap_failed:
    xor eax, eax
.unmap_done:
    add rsp, 8
    pop r12
    pop rbx
    ret

; vm_translate(RDI=VA) -> RAX=PA+offset or 0 when not present.
vm_translate:
    push rbx
    push r12
    sub rsp, 8
    mov r12, rdi
    mov rdi, r12
    xor esi, esi
    call vm_ensure_pte
    test rax, rax
    jz .translate_failed
    mov rbx, rax
    mov rax, [rbx]
    test al, 1
    jz .translate_failed
    mov rdx, 0x000FFFFFFFFFF000
    and rax, rdx
    mov rdx, r12
    and rdx, 0xFFF
    or rax, rdx
    jmp .translate_done
.translate_failed:
    xor eax, eax
.translate_done:
    add rsp, 8
    pop r12
    pop rbx
    ret

; vm_prepare_range(RDI=start, RSI=end-exclusive) -> creates/splits all leaf tables
; without changing the inherited leaf permissions.
vm_prepare_range:
    push r12
    push r13
    sub rsp, 8
    mov r12, rdi
    mov r13, rsi
    and r12, -4096
    add r13, 4095
    jc .prepare_done
    and r13, -4096
.prepare_loop:
    cmp r12, r13
    jae .prepare_done
    mov rdi, r12
    xor esi, esi
    call vm_ensure_pte
    test rax, rax
    jz .prepare_done
    add r12, 4096
    jmp .prepare_loop
.prepare_done:
    add rsp, 8
    pop r13
    pop r12
    ret

; vm_protect_range(RDI=start, RSI=end-exclusive, RDX=PTE flags) -> EAX=0/-1.
vm_protect_range:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    and r12, -4096
    add r13, 4095
    jc .protect_failed
    and r13, -4096

.protect_loop:
    cmp r12, r13
    jae .protect_ok
    mov rdi, r12
    xor esi, esi
    call vm_ensure_pte
    test rax, rax
    jz .protect_failed
    mov rbx, rax
    mov rax, [rbx]
    test al, 1
    jz .protect_failed
    mov rcx, 0x000FFFFFFFFFF000
    and rax, rcx
    mov rdx, r14
    mov rcx, 0x80000000000001FE
    and rdx, rcx
    cmp byte [vm_nx_active], 1
    je .protect_flags_ready
    mov rcx, 0x7FFFFFFFFFFFFFFF
    and rdx, rcx
.protect_flags_ready:
    or rax, rdx
    or rax, VM_PRESENT
    mov [rbx], rax
    invlpg [r12]
    add r12, VM_PAGE_SIZE
    jmp .protect_loop
.protect_ok:
    xor eax, eax
    jmp .protect_done
.protect_failed:
    mov eax, -1
.protect_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_create_address_space() -> new PML4 physical address or 0.
; The first 4 GiB supervisor map is shared; PDPT[0] is private per process.
vm_create_address_space:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    call alloc_page
    test rax, rax
    jz .space_failed
    mov r12, rax

    call alloc_page
    test rax, rax
    jz .space_release_root
    mov r13, rax

    lea rsi, [pml4_table]
    mov rdi, r12
    mov ecx, 512
    cld
    rep movsq

    lea rsi, [pdpt_table]
    mov rdi, r13
    mov ecx, 512
    rep movsq

    mov rax, r13
    or rax, 7
    mov [r12], rax
    mov rax, r12
    jmp .space_done

.space_release_root:
    mov rdi, r12
    call free_page
.space_failed:
    xor eax, eax
.space_done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

section .rodata
msg_vm_nx:    db 'VM: 4 KiB page tables ready; NX and CR0.WP active.',10,0
msg_vm_no_nx: db 'VM: 4 KiB page tables ready; CPU has no NX support.',10,0

section .bss
alignb 8
vm_nx_active: resb 1
