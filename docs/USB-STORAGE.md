# USB storage implementation plan

## What exists now
`kernel/usb.asm` scans PCI configuration space for USB host-controller class code `0x0C03`:
- UHCI (`0x00`): commonly used for USB 1.x.
- OHCI (`0x10`): commonly used for USB 1.x.
- EHCI (`0x20`): USB 2.0 high-speed controller.
- xHCI (`0x30`): newer controller, reported for diagnostics only.

This is PCI discovery, not a USB driver. No ports are reset and no USB device is enumerated.

## Required stages
1. Read PCI BARs and enable I/O or memory decoding and bus mastering as required.
2. Implement UHCI and OHCI schedules for USB 1.x, plus EHCI schedules for USB 2.0.
3. Reset and enumerate root-hub ports; assign USB addresses and read descriptors.
4. Select Mass Storage interfaces using Bulk-Only Transport (BOT).
5. Implement SCSI INQUIRY, TEST UNIT READY, READ CAPACITY, READ(10), and WRITE(10).
6. Expose a sector-based block-device API.
7. Implement FAT32 mount, directory traversal and safe sector writes.
8. Integrate the persistent filesystem with the shell and editor (F2 should save to the selected USB volume).

## Data integrity
Do not enable writes until controller reset, transfer completion/error handling, device capacity, FAT metadata updates and flush behavior are tested. A wrong sector write can corrupt a flash drive. USB storage writes remain disabled until these layers exist.
