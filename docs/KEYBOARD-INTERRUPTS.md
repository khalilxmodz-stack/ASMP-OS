# Keyboard and CPU exception handling

## Keyboard

The kernel now initializes the legacy 8042 controller, enables the first PS/2 port and IRQ1, drains stale controller output, and requests keyboard scanning. The IRQ1 path queues raw scan-code set 1 bytes into a 128-byte single-producer/single-consumer ring buffer.

The input translator tracks Shift, Caps Lock, Ctrl, Alt and E0 extended-key state. It returns ASCII for ordinary keys, F1-F12 tokens (0xF1-0xFC), and tokens for arrows/Home/End/Delete.

The PS/2 driver assumes a legacy keyboard controller is present and currently uses a US keymap. USB keyboards, layouts such as FR/AR, typematic configuration and full 8042 timeout/error recovery remain future work.

## Exceptions

IDT vectors 0-31 now point to dedicated stubs. Stubs normalize the stack so that handlers can inspect a vector number, error code and saved instruction pointer in a consistent frame. CPU-generated error codes are handled for the architectural error-code exceptions.

The fatal handler prints the exception name, error code and RIP, then halts. This is diagnostic handling, not a recoverable exception framework. A dedicated TSS/IST stack for double fault, page-fault address reporting (CR2), stack unwinding and user/kernel fault isolation are not implemented yet.
