OUTPUT_FORMAT(elf64-x86-64)
OUTPUT_ARCH(i386:x86-64)
ENTRY(_start)

SECTIONS
{
    . = 1M;
    __kernel_start = .;
    __multiboot_start = .;
    .multiboot ALIGN(8) : { KEEP(*(.multiboot)) }
    __multiboot_end = .;

    __text_start = ALIGN(., 4K);
    .text __text_start : { *(.text.boot) *(.text .text.*) }
    __text_end = .;

    __rodata_start = ALIGN(., 4K);
    .rodata __rodata_start : { *(.rodata .rodata.*) }
    __rodata_end = .;

    __data_start = ALIGN(., 4K);
    .data __data_start : { *(.data .data.*) }
    __data_end = .;

    __bss_start = ALIGN(., 4K);
    .bss __bss_start : {
        *(COMMON)
        *(.bss .bss.*)
    }
    __bss_end = .;

    . = ALIGN(., 4K);
    __kernel_end = .;
    /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) }
}
