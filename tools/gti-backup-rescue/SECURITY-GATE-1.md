# Gate 1 security policy

## Allowed
- Enumerate block devices and partitions using lsblk.
- Read kernel-reported model, serial, capacity, transport, removable/read-only flags and mountpoints.
- Write the text report only to the Live environment's own log directory.

## Forbidden in Gate 1
- dd, partclone, ocs-onthefly, mkfs, wipefs, partition-table changes.
- Mounting or unmounting volumes.
- Filesystem repair.
- Changing read-only flags.
- Backup or cloning.
- Writing to internal or external disks.

## Caveats
- RO=0 is not permission to write.
- Missing or duplicated serials are unsafe for future automated disk selection.
- SMART status is not an absolute guarantee of disk health.
- BitLocker and LUKS are not unlocked automatically.
- Gate 1 does not infer which physical disk booted the machine.

## Next gates
Gate 2: file backup to an explicitly selected destination with source/destination identity checks, free-space checks and no silent overwrite.
Gate 3: SMART/NVMe, encryption, LVM, RAID, swap and device-mapper awareness.
Gate 4: optional offline cloning, disabled by default, with independent confirmation.
Gate 5: disposable virtual-disk tests and UEFI, legacy BIOS and Ventoy boot validation.
