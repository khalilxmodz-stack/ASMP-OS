# Built-in NASM-style F5 support

## Editor action

F5 calls `nasm_compile_run` directly on the editor buffer. It does not invoke a shell script or require a second computer command. The built-in assembler emits real x86-64 instruction bytes into a bounded buffer, then a restricted virtual CPU interprets those bytes. This avoids running arbitrary editor input with kernel privilege.

Example accepted by F5:

```asm
BITS 64
section .text
global _start
_start:
    mov rax, 0x61
    add rax, 1
    ret
```

Expected VM output:

```text
RAX = 0x0000000000000062
```

## Supported subset

- Directives/metadata: `BITS 64`, `DEFAULT REL`, `ORG`, `SECTION`, `GLOBAL`, and simple label-only lines.
- `mov rax|rbx|rcx|rdx, imm64`
- `add rax, imm` and `sub rax, imm`
- `inc rax`, `dec rax`
- `xor rax, rax`
- `nop`, `hlt`, `ret`
- Decimal and `0x` hexadecimal constants.

It does not implement the complete NASM language: macros, includes, data directives, relocations, symbol resolution, branches, memory operands, calling conventions, I/O instructions and arbitrary x86 opcodes are not supported. Labels are accepted as syntax but are not resolved or callable.

## Full official NASM (host toolchain)

The repository includes `tools/asmp-nasm-assemble.sh`, which invokes the official NASM executable with warnings treated as errors. It supports the `bin` and `elf64` output formats and therefore uses the real NASM parser, macro expander, preprocessor, instruction encoder, section and symbol support. The CI assembles `examples/nasm_full_smoke.asm`, which exercises macros, symbols, data sections, RIP-relative addressing and memory operands.

~~~sh
./tools/asmp-nasm-assemble.sh elf64 examples/nasm_full_smoke.asm build/nasm_full_smoke.o
./tools/asmp-nasm-assemble.sh bin examples/nasm_smoke.asm build/nasm_smoke.bin
~~~

This is a complete official NASM **host-side build toolchain**, not a NASM executable running inside the OS. Porting NASM into ASMP-OS still requires a C runtime/libc compatibility layer, file APIs, a process ABI and an application loader. F5 intentionally remains a separate bounded subset VM until that runtime exists.
