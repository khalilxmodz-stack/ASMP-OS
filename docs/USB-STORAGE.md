# USB storage development status

## Controller backends

PCI discovery recognizes UHCI/OHCI (USB 1.x) and EHCI (USB 2.0).

- UHCI/OHCI: controller reset and an idle DMA schedule are initialized; EHCI can hand full/low-speed ports to companion controllers. Device enumeration and control/bulk transactions for these two backends are not implemented yet.
- EHCI: an asynchronous QH schedule, qTD control transfer and qTD bulk transfer path is present. Direct high-speed root ports are reset and enumerated. Full/low-speed devices are handed to companions.

The current EHCI backend assumes identity-mapped MMIO and DMA below 4 GiB, one direct high-speed device, no hubs, and a legacy PCI controller visible through configuration mechanism #1. The single async QH is paused while software rebuilds its overlay, then resumed before waiting for completion. EHCI BIOS ownership handoff, companion enumeration, hub routing and broad hardware recovery are outstanding.

## EHCI enumeration

The current root-port path:
1. Detects connected EHCI root ports and powers/resets them.
2. Requests the first eight bytes of the device descriptor.
3. Assigns a USB address.
4. Reads the 18-byte device descriptor and configuration descriptor.
5. Searches for class 08h / subclass 06h / protocol 50h (Mass Storage / SCSI transparent / BOT).
6. Sets the device configuration and passes bulk endpoint addresses/max-packet sizes to the MSC layer.

Only one configuration and one direct high-speed Mass Storage device are handled. No hub traversal or alternate interface selection is implemented.

## Mass Storage and block-device path

`usb_msc.asm` sends BOT CBW, optional data and CSW stages through EHCI bulk endpoints. It validates CSW signature/tag/status and sends SCSI TEST UNIT READY, INQUIRY and READ CAPACITY before registering the disk with `blockdev.asm`.

The block callbacks issue one-sector READ(10)/WRITE(10) transactions over BOT. Before registration, attach validates the READ CAPACITY block size and performs a non-destructive READ(10) of LBA 0. In CI builds only, a disposable QEMU image also receives a WRITE(10) to LBA 1 followed by READ(10) and a byte-for-byte comparison. The normal build never writes a boot-time test pattern to a physical flash drive. The QEMU job checks sector reads, the CI-only write/readback, and 512-byte block-device registration. BOT reset recovery, retry policy, multi-sector aggregation, write-cache flush and physical-device verification are still pending.

The QEMU CI job creates a disposable 64 MiB raw disk and attaches it to an emulated EHCI controller. A passing QEMU test checks a virtual device, not all physical USB controllers or flash drives.

## FAT32 and editor persistence

`fat32.asm` currently validates the BPB and computes cluster-to-LBA mappings only. Partition selection, FAT chain walking, directory traversal, file creation/update, allocation, flush and recovery are not implemented. The editor's F2 key therefore still writes to RAMFS, not the USB disk.

Do not use this build to write to important flash-drive data until physical-device tests and filesystem consistency tests are complete.
