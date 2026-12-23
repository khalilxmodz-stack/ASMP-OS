# Real NASM integration status

NASM is the actual assembler used to build the ASMP-OS kernel and the CI pipeline. The in-kernel editor still has the temporary ASM-Lite interpreter for F5; it is not a full NASM implementation.

Running NASM from inside this bare-metal kernel requires an executable NASM port and supporting OS facilities (file I/O, memory allocation, process/runtime interface, and a safe executable loader). This repository does not have those facilities yet, so an in-kernel F5-to-NASM claim would be misleading.

For now, real NASM flat-binary compilation is available from the development environment:

```sh
./tools/asmp-nasm-build.sh examples/nasm_smoke.asm build/nasm_smoke.bin
```

The CI job runs the same script using the installed NASM tool. The next runtime milestone is a user-mode program ABI and file-backed process loader; after that NASM can be ported as a standalone application rather than embedded in the kernel.
