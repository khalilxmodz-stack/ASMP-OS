# ASMP-ASM-Lite v0.1

ASM-Lite is an educational interpreter, not a complete NASM assembler and not a native machine-code executor.

## Supported syntax

```asm
mov rax, 10
add rax, 5
sub rax, 2
inc rax
dec rax
hlt
```

- `mov rax, NUMBER` sets the virtual RAX register.
- `add rax, NUMBER` adds to it.
- `sub rax, NUMBER` subtracts from it.
- `inc rax` increments it.
- `dec rax` decrements it.
- `hlt` ends the program.
- A semicolon at the start of a line starts a comment.
- Numbers may be decimal (`42`) or hexadecimal (`0x2A`).

The interpreter displays the final virtual RAX value. It does not support labels, memory operands, jumps, macros, NASM directives, or arbitrary .asm syntax.

## Run
1. Enter `edit hello.asm` in the shell.
2. Type a program using the supported syntax.
3. Press F2 to save into temporary RAMFS.
4. Press F5 to run the current buffer.
5. Press ESC to return to the shell.

Saved files disappear when the machine is rebooted.
