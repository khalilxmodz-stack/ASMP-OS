BITS 64
default rel

%define PMM_PAGE_SHIFT       12
%define PMM_PAGE_SIZE        4096
%define PMM_PAGE_COUNT       1048576       ; identity map covers physical 0..4 GiB
%define PMM_BITMAP_QWORDS    16384
%define PMM_FIRST_PAGE       256           ; keep the first MiB reserved
%define HEAP_MAX_CHUNKS      256
%define HEAP_GROWTH_PAGES    4

section .text
global memory_init
global alloc_page
global pmm_alloc_page
global free_page
global pmm_free_page
global pmm_get_free_page_count
global kmalloc
global kfree

extern screen_print
extern screen_print_hex64
extern __kernel_start
extern __kernel_end

; ---------------------------------------------------------------------------
; memory_init(RDI=Multiboot2 boot magic, RSI=physical MBI address)
; The kernel currently identity maps the first 4 GiB, so only frames inside
; that range are eligible for allocation.
; ---------------------------------------------------------------------------
memory_init:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cld

    mov r12d, edi
    mov r13, rsi
    mov byte [pmm_ready], 0
    mov qword [pmm_free_count], 0
    mov qword [pmm_search_hint], PMM_FIRST_PAGE
    mov qword [heap_chunk_count], 0

    ; A set bit means unavailable. Start conservatively: every frame is used.
    lea rdi, [pmm_bitmap]
    mov rax, -1
    mov ecx, PMM_BITMAP_QWORDS
    rep stosq

    ; Only alloc_page-owned frames may be passed to free_page.
    lea rdi, [pmm_allocated]
    xor eax, eax
    mov ecx, PMM_BITMAP_QWORDS
    rep stosq

    cmp r12d, 0x36D76289
    jne .invalid_map
    test r13, r13
    jz .invalid_map

    mov eax, [r13]                ; Multiboot2 total_size
    cmp eax, 16
    jb .invalid_map
    cmp eax, 0x01000000           ; reject an implausibly large info block
    ja .invalid_map
    mov [pmm_mbi_size], rax

    mov r14, r13
    add r14, rax
    jc .invalid_map
    mov rax, 0x100000000
    cmp r14, rax
    ja .invalid_map

    ; Pass 1: release only complete pages described as usable RAM (type 1).
    mov byte [pmm_map_found], 0
    lea r15, [r13 + 8]
.map_tag_loop:
    lea rax, [r15 + 8]
    cmp rax, r14
    ja .invalid_map
    mov eax, [r15 + 4]
    cmp eax, 8
    jb .invalid_map
    mov r12, r15
    add r12, rax                  ; tag end
    jc .invalid_map
    cmp r12, r14
    ja .invalid_map

    cmp dword [r15], 0            ; end tag
    je .map_done
    cmp dword [r15], 6            ; Multiboot2 memory-map tag
    jne .map_next
    cmp eax, 16
    jb .map_next
    cmp dword [r15 + 12], 0       ; memory-map entry version 0
    jne .map_next
    mov r8d, [r15 + 8]            ; entry_size
    cmp r8d, 24
    jb .map_next
    mov byte [pmm_map_found], 1
    lea rbx, [r15 + 16]
.map_entry_loop:
    lea rax, [rbx + r8]
    cmp rax, r12
    ja .map_next                  ; ignore a truncated final entry
    cmp dword [rbx + 16], 1      ; type 1 = available RAM
    jne .map_entry_next
    mov rdi, [rbx]                ; base_addr
    mov rsi, [rbx + 8]            ; length
    call pmm_make_usable
.map_entry_next:
    add rbx, r8
    jmp .map_entry_loop

.map_next:
    mov r15, r12
    add r15, 7
    and r15, -8
    jmp .map_tag_loop

.map_done:
    cmp byte [pmm_map_found], 1
    jne .invalid_map

    ; Reserve low firmware memory and the complete linked kernel image,
    ; including bootstrap page tables, bootstrap stack, PMM bitmaps and ISTs.
    xor edi, edi
    mov esi, 0x00100000
    call pmm_reserve_range

    lea rdi, [__kernel_start]
    lea rax, [__kernel_end]
    sub rax, rdi
    mov rsi, rax
    call pmm_reserve_range

    ; Keep Multiboot2 tags and their backing storage unavailable to the PMM.
    mov rdi, r13
    mov rsi, [pmm_mbi_size]
    call pmm_reserve_range

    ; Pass 2: reserve every Multiboot2 module [mod_start, mod_end) range.
    lea r15, [r13 + 8]
.module_tag_loop:
    lea rax, [r15 + 8]
    cmp rax, r14
    ja .invalid_map
    mov eax, [r15 + 4]
    cmp eax, 8
    jb .invalid_map
    mov r12, r15
    add r12, rax
    jc .invalid_map
    cmp r12, r14
    ja .invalid_map
    cmp dword [r15], 0
    je .initialization_done
    cmp dword [r15], 3            ; module tag
    jne .module_next
    cmp eax, 16
    jb .module_next
    mov edi, [r15 + 8]
    mov edx, [r15 + 12]
    cmp edx, edi
    jbe .module_next
    mov esi, edx
    sub esi, edi
    call pmm_reserve_range
.module_next:
    mov r15, r12
    add r15, 7
    and r15, -8
    jmp .module_tag_loop

.initialization_done:
    mov byte [pmm_ready], 1
    lea rdi, [msg_pmm_ready]
    call screen_print
    mov rax, [pmm_free_count]
    shl rax, PMM_PAGE_SHIFT
    call screen_print_hex64
    lea rdi, [msg_newline]
    call screen_print
    jmp .done

.invalid_map:
    mov byte [pmm_ready], 0
    lea rdi, [msg_pmm_invalid]
    call screen_print
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; RDI=base, RSI=length. Release only full pages completely inside a usable
; memory-map range. Overlapping map entries do not inflate the free count.
pmm_make_usable:
    test rsi, rsi
    jz .usable_done
    mov rax, rdi
    add rax, rsi
    jc .usable_done
    mov rdx, 0x100000000
    cmp rdi, rdx
    jae .usable_done
    cmp rax, rdx
    jbe .usable_end_ok
    mov rax, rdx
.usable_end_ok:
    add rdi, PMM_PAGE_SIZE - 1
    jc .usable_done
    and rdi, -PMM_PAGE_SIZE
    and rax, -PMM_PAGE_SIZE
    cmp rax, rdi
    jbe .usable_done
    shr rdi, PMM_PAGE_SHIFT
    shr rax, PMM_PAGE_SHIFT
    mov rdx, rax
    mov rcx, rdi
.usable_loop:
    cmp rcx, rdx
    jae .usable_done
    btr qword [rel pmm_bitmap], rcx
    jnc .usable_next
    inc qword [pmm_free_count]
.usable_next:
    inc rcx
    jmp .usable_loop
.usable_done:
    ret

; RDI=base, RSI=length. Mark every page touched by a reserved range as used.
; The allocated bitmap intentionally remains clear for reserved frames.
pmm_reserve_range:
    test rsi, rsi
    jz .reserve_done
    mov rax, rdi
    add rax, rsi
    jc .reserve_done
    mov rdx, 0x100000000
    cmp rdi, rdx
    jae .reserve_done
    cmp rax, rdx
    jbe .reserve_end_ok
    mov rax, rdx
.reserve_end_ok:
    and rdi, -PMM_PAGE_SIZE
    add rax, PMM_PAGE_SIZE - 1
    jc .reserve_done
    and rax, -PMM_PAGE_SIZE
    cmp rax, rdi
    jbe .reserve_done
    shr rdi, PMM_PAGE_SHIFT
    shr rax, PMM_PAGE_SHIFT
    mov rdx, rax
    mov rcx, rdi
.reserve_loop:
    cmp rcx, rdx
    jae .reserve_done
    bts qword [rel pmm_bitmap], rcx
    jc .reserve_next
    dec qword [pmm_free_count]
.reserve_next:
    inc rcx
    jmp .reserve_loop
.reserve_done:
    ret

; ---------------------------------------------------------------------------
; alloc_page() -> RAX=zeroed, 4 KiB-aligned physical address, or NULL.
; pmm_alloc_page is kept as a compatibility alias for earlier kernel code.
; The address is also directly usable because the bootstrap identity maps 4 GiB.
; ---------------------------------------------------------------------------
alloc_page:
pmm_alloc_page:
    pushfq
    cli
    cmp byte [pmm_ready], 1
    jne .alloc_failed

    mov r8, [pmm_search_hint]
    mov rcx, r8
.alloc_forward:
    cmp rcx, PMM_PAGE_COUNT
    jae .alloc_wrap
    bt qword [rel pmm_bitmap], rcx
    jnc .alloc_found
    inc rcx
    jmp .alloc_forward

.alloc_wrap:
    mov rcx, PMM_FIRST_PAGE
    cmp rcx, r8
    jae .alloc_failed
.alloc_wrap_loop:
    bt qword [rel pmm_bitmap], rcx
    jnc .alloc_found
    inc rcx
    cmp rcx, r8
    jb .alloc_wrap_loop
    jmp .alloc_failed

.alloc_found:
    bts qword [rel pmm_bitmap], rcx
    bts qword [rel pmm_allocated], rcx
    dec qword [pmm_free_count]
    lea r8, [rcx + 1]
    mov [pmm_search_hint], r8

    mov r8, rcx
    shl r8, PMM_PAGE_SHIFT
    mov rdi, r8
    xor eax, eax
    mov ecx, PMM_PAGE_SIZE / 8
    cld
    rep stosq
    mov rax, r8
    popfq
    ret

.alloc_failed:
    xor eax, eax
    popfq
    ret

; ---------------------------------------------------------------------------
; free_page(RDI=physical address) -> EAX=1 on success, 0 for invalid, reserved,
; unowned, or already-freed frames. This rejects double-free and reserved pages.
; ---------------------------------------------------------------------------
free_page:
pmm_free_page:
    pushfq
    cli
    cmp byte [pmm_ready], 1
    jne .free_failed
    test rdi, PMM_PAGE_SIZE - 1
    jnz .free_failed
    mov rax, 0x100000000
    cmp rdi, rax
    jae .free_failed
    mov rcx, rdi
    shr rcx, PMM_PAGE_SHIFT
    bt qword [rel pmm_allocated], rcx
    jnc .free_failed
    bt qword [rel pmm_bitmap], rcx
    jnc .free_failed

    btr qword [rel pmm_allocated], rcx
    btr qword [rel pmm_bitmap], rcx
    inc qword [pmm_free_count]
    cmp rcx, [pmm_search_hint]
    jae .free_success
    mov [pmm_search_hint], rcx
.free_success:
    mov eax, 1
    popfq
    ret
.free_failed:
    xor eax, eax
    popfq
    ret

pmm_get_free_page_count:
    mov rax, [pmm_free_count]
    ret

; Allocate a contiguous run of physical pages. RDI=page count, RAX=base/NULL.
; Used by the heap because the current bootstrap uses an identity map.
pmm_alloc_contiguous_pages:
    push rbx
    push r12
    push r13
    push r14
    push r15
    pushfq
    cli

    mov r12, rdi
    test r12, r12
    jz .contig_failed
    cmp byte [pmm_ready], 1
    jne .contig_failed
    cmp r12, [pmm_free_count]
    ja .contig_failed

    mov r13, [pmm_search_hint]    ; original search hint for wrap boundary
    mov r14, r13                  ; candidate frame
    mov r15, PMM_PAGE_COUNT       ; first pass ends at the identity-map limit

.contig_search:
    lea rax, [r14 + r12]
    cmp rax, r15
    ja .contig_range_done
    mov rbx, r14
    mov rcx, r12
.contig_check_run:
    bt qword [rel pmm_bitmap], rbx
    jc .contig_blocked
    inc rbx
    dec rcx
    jnz .contig_check_run
    jmp .contig_found

.contig_blocked:
    lea r14, [rbx + 1]            ; skip the first occupied frame
    jmp .contig_search

.contig_range_done:
    cmp r15, PMM_PAGE_COUNT
    jne .contig_failed            ; wrapped search has also been exhausted
    mov r14, PMM_FIRST_PAGE
    mov r15, r13
    jmp .contig_search

.contig_found:
    mov rbx, r14
    mov rcx, r12
.contig_mark:
    bts qword [rel pmm_bitmap], rbx
    bts qword [rel pmm_allocated], rbx
    inc rbx
    dec rcx
    jnz .contig_mark
    sub [pmm_free_count], r12
    lea rax, [r14 + r12]
    mov [pmm_search_hint], rax
    mov rax, r14
    shl rax, PMM_PAGE_SHIFT
    jmp .contig_done

.contig_failed:
    xor eax, eax
.contig_done:
    popfq
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------------------
; ---------------------------------------------------------------------------
; Heap block layout (16-byte aligned):
;   +0 qword: total block size, bit 0 = allocated
;   +8 qword: previous physical block size (0 for first block)
; The heap uses contiguous PMM-backed chunks and coalesces adjacent frees.
; ---------------------------------------------------------------------------
kmalloc:
    push rbx
    push r12
    push r13
    push r14
    push r15
    pushfq
    cli
    sub rsp, 8

    test rdi, rdi
    jz .heap_failed
    mov r12, rdi
    add r12, 31
    jc .heap_failed
    and r12, -16
    cmp r12, 16
    jae .heap_size_ready
    mov r12, 32
.heap_size_ready:
    xor r13d, r13d
    mov r14, [heap_chunk_count]

.heap_scan_chunk:
    cmp r13, r14
    jae .heap_grow
    imul rax, r13, 24
    lea rbx, [heap_chunks + rax]
    mov r15, [rbx]
    mov rax, [rbx + 8]
    add rax, r15
    jc .heap_next_chunk
    mov [heap_scan_end], rax

.heap_scan_block:
    cmp r15, [heap_scan_end]
    jae .heap_next_chunk
    mov rdx, [r15]
    mov rcx, rdx
    and rcx, -16
    cmp rcx, 16
    jb .heap_next_chunk
    lea rax, [r15 + rcx]
    cmp rax, [heap_scan_end]
    ja .heap_next_chunk
    test dl, 1
    jnz .heap_skip_block
    cmp rcx, r12
    jb .heap_skip_block

    mov rdx, rcx
    sub rdx, r12
    cmp rdx, 32
    jb .heap_use_whole
    mov qword [r15], r12
    or qword [r15], 1
    lea rax, [r15 + r12]
    mov [rax], rdx
    mov [rax + 8], r12
    lea rcx, [rax + rdx]
    cmp rcx, [heap_scan_end]
    jae .heap_alloc_done
    mov [rcx + 8], rdx
    jmp .heap_alloc_done

.heap_use_whole:
    mov rdx, rcx
    or rdx, 1
    mov [r15], rdx
    lea rax, [r15 + rcx]
    cmp rax, [heap_scan_end]
    jae .heap_alloc_done
    mov [rax + 8], rcx

.heap_alloc_done:
    lea rax, [r15 + 16]
    jmp .heap_done

.heap_skip_block:
    add r15, rcx
    jmp .heap_scan_block

.heap_next_chunk:
    inc r13
    jmp .heap_scan_chunk

.heap_grow:
    cmp r14, HEAP_MAX_CHUNKS
    jae .heap_failed
    mov rax, r12
    add rax, PMM_PAGE_SIZE - 1
    jc .heap_failed
    shr rax, PMM_PAGE_SHIFT
    cmp rax, HEAP_GROWTH_PAGES
    jae .heap_pages_ready
    mov eax, HEAP_GROWTH_PAGES
.heap_pages_ready:
    mov r15, rax
    mov rdi, r15
    call pmm_alloc_contiguous_pages
    test rax, rax
    jz .heap_failed
    mov r13, rax
    mov r14, r15
    shl r14, PMM_PAGE_SHIFT
    mov rdi, r13
    xor eax, eax
    mov rcx, r14
    shr rcx, 3
    cld
    rep stosq

    mov rax, [heap_chunk_count]
    imul rax, 24
    lea rbx, [heap_chunks + rax]
    mov [rbx], r13
    mov [rbx + 8], r14
    mov qword [rbx + 16], 0
    mov [r13], r14
    mov qword [r13 + 8], 0
    inc qword [heap_chunk_count]
    jmp .heap_size_ready

.heap_failed:
    xor eax, eax
.heap_done:
    add rsp, 8
    popfq
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; kfree(pointer) -> 1 on success, 0 for invalid or already-freed pointer.
kfree:
    push rbx
    push r12
    push r13
    push r14
    push r15
    pushfq
    cli
    mov r12, rdi
    test r12, r12
    jz .free_heap_failed
    test r12, 0xF
    jnz .free_heap_failed

    xor r13d, r13d
    mov r14, [heap_chunk_count]
.find_heap_chunk:
    cmp r13, r14
    jae .free_heap_failed
    imul rax, r13, 24
    lea rbx, [heap_chunks + rax]
    mov r15, [rbx]
    mov rax, [rbx + 8]
    add rax, r15
    jc .next_heap_chunk
    lea rdx, [r15 + 16]
    cmp r12, rdx
    jb .next_heap_chunk
    cmp r12, rax
    jae .next_heap_chunk
    mov r14, rbx               ; retain this chunk's metadata pointer
    jmp .found_heap_chunk
.next_heap_chunk:
    inc r13
    jmp .find_heap_chunk

.found_heap_chunk:
    mov rbx, r12
    sub rbx, 16
    mov rax, [rbx]
    test al, 1
    jz .free_heap_failed
    mov rdx, rax
    and rdx, -16
    cmp rdx, 32
    jb .free_heap_failed
    lea rax, [rbx + rdx]
    mov rcx, [r14]
    add rcx, [r14 + 8]
    cmp rax, rcx
    ja .free_heap_failed

    mov [rbx], rdx             ; mark free

    ; Coalesce the next block when it is free.
    lea rax, [rbx + rdx]
    cmp rax, rcx
    jae .coalesce_previous
    mov rsi, [rax]
    test sil, 1
    jnz .coalesce_previous
    and rsi, -16
    cmp rsi, 16
    jb .free_heap_failed
    add rdx, rsi
    mov [rbx], rdx

.coalesce_previous:
    mov rax, [rbx + 8]
    test rax, rax
    jz .update_following
    mov rsi, [r14]
    mov rdi, rbx
    sub rdi, rax
    cmp rdi, rsi
    jb .update_following
    mov rsi, [rdi]
    test sil, 1
    jnz .update_following
    and rsi, -16
    cmp rsi, 16
    jb .free_heap_failed
    add rsi, rdx
    mov [rdi], rsi
    mov rbx, rdi
    mov rdx, rsi

.update_following:
    mov rcx, [r14]
    add rcx, [r14 + 8]
    lea rax, [rbx + rdx]
    cmp rax, rcx
    jae .free_heap_ok
    mov [rax + 8], rdx
.free_heap_ok:
    mov eax, 1
    jmp .free_heap_done
.free_heap_failed:
    xor eax, eax
.free_heap_done:
    popfq
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

section .rodata
msg_pmm_ready: db 'PMM: Multiboot2 memory map parsed; free bytes: ',0
msg_pmm_invalid: db 'PMM: invalid/missing Multiboot2 memory map; allocation disabled.',10,0
msg_newline: db 10,0

section .bss
alignb 4096
pmm_bitmap:       resq PMM_BITMAP_QWORDS
alignb 4096
pmm_allocated:    resq PMM_BITMAP_QWORDS
alignb 8
pmm_free_count:   resq 1
pmm_search_hint:  resq 1
pmm_mbi_size:     resq 1
heap_chunk_count: resq 1
heap_scan_end:    resq 1
pmm_ready:        resb 1
pmm_map_found:    resb 1
alignb 16
heap_chunks:      resq HEAP_MAX_CHUNKS * 3
