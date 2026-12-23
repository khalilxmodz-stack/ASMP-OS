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

## Full NASM

The existing `tools/asmp-nasm-build.sh` remains a host-side development helper for the official NASM executable. Porting complete NASM into ASMP-OS requires a C runtime/libc compatibility layer, file APIs, a process ABI and a standalone application loader. F5's built-in subset is not presented as the full official NASM toolchain.
