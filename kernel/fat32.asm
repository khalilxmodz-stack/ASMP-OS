BITS 64
default rel
section .text
 global fat32_mount
 global fat32_is_mounted
 global fat32_cluster_lba
 global fat32_sector_read
 global fat32_sector_write
 extern blockdev_read
 extern blockdev_write

fat32_mount:
    push rbx
    push r12
    sub rsp, 8
    mov byte [fat32_mounted], 0
    lea rdx, [fat32_boot_sector]
    xor edi, edi
    mov esi, 1
    call blockdev_read
    test eax, eax
    jnz .mount_bad
    cmp word [fat32_boot_sector + 510], 0xAA55
    jne .mount_bad
    cmp word [fat32_boot_sector + 11], 512
    jne .mount_bad

    movzx eax, byte [fat32_boot_sector + 13]
    test eax, eax
    jz .mount_bad
    cmp eax, 128
    ja .mount_bad
    lea ebx, [rax - 1]
    test eax, ebx
    jnz .mount_bad
    mov [fat32_sectors_per_cluster], eax

    movzx eax, word [fat32_boot_sector + 14]
    test eax, eax
    jz .mount_bad
    mov [fat32_reserved_sectors], eax

    movzx eax, byte [fat32_boot_sector + 16]
    cmp eax, 1
    jb .mount_bad
    cmp eax, 2
    ja .mount_bad
    mov [fat32_fat_count], eax

    mov eax, [fat32_boot_sector + 36]
    test eax, eax
    jz .mount_bad
    mov [fat32_fat_sectors], eax

    mov eax, [fat32_boot_sector + 44]
    cmp eax, 2
    jb .mount_bad
    mov [fat32_root_cluster], eax

    mov eax, [fat32_boot_sector + 32]
    test eax, eax
    jnz .total_ready
    movzx eax, word [fat32_boot_sector + 19]
.total_ready:
    test eax, eax
    jz .mount_bad
    mov [fat32_total_sectors], eax

    cmp word [fat32_boot_sector + 17], 0
    jne .mount_bad
    cmp word [fat32_boot_sector + 22], 0
    jne .mount_bad

    mov eax, [fat32_reserved_sectors]
    mov ecx, [fat32_fat_count]
    imul ecx, [fat32_fat_sectors]
    add eax, ecx
    jc .mount_bad
    cmp eax, [fat32_total_sectors]
    jae .mount_bad
    mov [fat32_data_lba], eax

    mov byte [fat32_mounted], 1
    xor eax, eax
    jmp .mount_done
.mount_bad:
    mov eax, -1
.mount_done:
    add rsp, 8
    pop r12
    pop rbx
    ret

fat32_is_mounted:
    movzx eax, byte [fat32_mounted]
    ret

fat32_cluster_lba:
    cmp byte [fat32_mounted], 1
    jne .cluster_bad
    cmp rdi, 2
    jb .cluster_bad
    mov rax, rdi
    sub rax, 2
    mov ecx, [fat32_sectors_per_cluster]
    imul rax, rcx
    jo .cluster_bad
    mov edx, [fat32_data_lba]
    add rax, rdx
    jc .cluster_bad
    mov edx, [fat32_total_sectors]
    cmp rax, rdx
    jae .cluster_bad
    ret
.cluster_bad:
    mov rax, -1
    ret

fat32_sector_read:
    cmp byte [fat32_mounted], 1
    jne .read_bad
    jmp blockdev_read
.read_bad:
    mov eax, -1
    ret

fat32_sector_write:
    cmp byte [fat32_mounted], 1
    jne .write_bad
    jmp blockdev_write
.write_bad:
    mov eax, -1
    ret

section .bss
align 16
fat32_boot_sector:         resb 512
fat32_sectors_per_cluster: resd 1
fat32_reserved_sectors:    resd 1
fat32_fat_count:           resd 1
fat32_fat_sectors:         resd 1
fat32_root_cluster:        resd 1
fat32_total_sectors:       resd 1
fat32_data_lba:            resd 1
fat32_mounted:             resb 1
