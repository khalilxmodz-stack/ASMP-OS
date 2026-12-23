# USB storage development status

## PCI discovery and controller initialization

The USB command scans PCI buses/devices/functions for class 0x0C, subclass 0x03 and recognizes:
- UHCI (programming interface 0x00): USB 1.1 full/low-speed host controller.
- OHCI (0x10): USB 1.1 host controller.
- EHCI (0x20): USB 2.0 high-speed host controller.

The first controller bring-up modules:
- Enable PCI I/O or memory decoding and bus mastering.
- Reset UHCI/OHCI/EHCI engines.
- Allocate low-memory DMA pages from the early page allocator.
- Set up a terminated UHCI frame list, an OHCI HCCA, or an EHCI periodic frame list.
- Start the controller engine and report discovered/initialized counts.

The drivers currently assume controller registers and DMA pages are identity-mapped below the first 4 GiB and DMA addresses fit below 4 GiB. EHCI BIOS ownership handoff and controller-specific error recovery are still required for broader hardware compatibility.

## USB Mass Storage protocol helpers

`usb_msc.asm` implements BOT CBW construction, CSW validation and SCSI READ(10)/WRITE(10) CDB construction. These routines validate/format protocol packets; they do not yet send USB transactions.

## Block device and FAT32 groundwork

`blockdev.asm` provides a checked 512-byte sector-device callback interface. `fat32.asm` reads and validates a FAT32 BPB, records geometry, computes cluster-to-LBA mappings and exposes checked sector read/write wrappers.

Directory traversal, FAT-chain allocation, file creation/update, partition-table selection and a real USB Mass Storage transport are not complete. The editor is therefore still using RAMFS, and saving to a USB flash drive is not supported yet.

## Required next steps

1. Implement USB host-controller transfer schedules and control/bulk transactions.
2. Enumerate root ports, issue SET_ADDRESS/SET_CONFIGURATION and parse interface/endpoint descriptors.
3. Find Mass Storage interfaces, implement BOT reset recovery and bulk IN/OUT with timeouts.
4. Implement SCSI INQUIRY, TEST UNIT READY, READ CAPACITY, READ(10) and WRITE(10) over those endpoints.
5. Register the resulting USB disk with blockdev.
6. Add MBR/GPT partition selection and complete FAT32 root/subdirectory lookup, file read, cluster allocation and durable writes.
7. Only then route editor F2 saves to FAT32.

Until transfer completion and sector-write tests pass, the kernel deliberately does not claim persistent USB storage support.
