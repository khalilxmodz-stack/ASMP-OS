# USB storage and FAT32 status

## USB controller and block-device path

PCI discovery recognizes UHCI/OHCI (USB 1.x) and EHCI (USB 2.0). The current mass-storage path enumerates one directly attached high-speed EHCI device, finds a USB Mass Storage / SCSI transparent / Bulk-Only interface, performs BOT CBW/data/CSW transfers, and executes SCSI INQUIRY, READ CAPACITY, READ(10), and WRITE(10).

The block-device layer exposes checked 512-byte sector reads and writes. It validates LBA ranges against the registered device capacity. UHCI/OHCI enumeration and transfers, hubs, multiple devices, BOT reset recovery, and broad hardware recovery are not implemented.

The EHCI implementation assumes identity-mapped controller registers and DMA below 4 GiB, one direct high-speed device, and a legacy PCI controller visible through configuration mechanism #1. EHCI BIOS ownership handoff and physical-device testing remain outstanding.

## FAT32 mount and files

After the USB block device is registered, ASMP-OS tries to mount a FAT32 volume:
- It accepts a FAT32 superfloppy (BPB at LBA 0) or the first valid primary MBR partition of type 0x0B or 0x0C.
- It validates the 512-byte sector size, sectors per cluster, reserved sectors, FAT count/size, total sectors, root cluster and FAT capacity.
- It reads and updates all FAT copies, follows root-directory cluster chains, allocates clusters, and updates file directory entries.
- File names currently use the root directory and uppercase 8.3 short names only. Subdirectories and VFAT long filenames are not yet supported.
- The editor is limited to 4096 bytes per file. F2 writes to FAT32 when mounted; otherwise it saves to temporary RAMFS. File reads check FAT32 first, then RAMFS. `ls` lists both sources.

Writes use a copy-on-write sequence: allocate a fresh chain, write data sectors, update the directory entry, then release the previous chain. The FSInfo free-count is marked unknown after allocation so it is not left stale. A transport error while updating the directory entry may leave allocated clusters behind; the filesystem is still experimental.

## CI tests and safety

CI creates a disposable 64 MiB FAT32 image, attaches it to QEMU as an EHCI USB Mass Storage device, mounts it, creates `ASMPTEST.TXT`, reads it back in the kernel and compares the bytes. The workflow then reads the file back with host mtools to verify persistence in the disk image.

This verifies the QEMU virtual device and the FAT32 file path; it does not prove compatibility with every physical flash drive or host controller. Do not use this experimental build with important USB data until it has been tested on a spare drive and filesystem consistency has been checked.

FAT32 partition selection, root-directory operations and cluster allocation are implemented, but automatic partition formatting, subdirectories, LFN, journaling, fsck, USB 1.x Mass Storage and USB hotplug are not implemented.
