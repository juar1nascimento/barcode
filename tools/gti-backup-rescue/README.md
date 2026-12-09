# GTI SESA Backup Rescue — Gate 1

This directory contains the initial source for a Debian Live rescue environment.

## Scope of Gate 1
- x86-64 Debian Live image.
- Designed for UEFI and legacy BIOS hybrid ISO boot.
- First menu provides disk inventory only.
- No mounting, repair, formatting, cloning, or backup writes are implemented in this gate.
- Windows and Linux disks are inventoried as block devices; encrypted data is not unlocked.

## Build in GitHub Actions
The workflow at `.github/workflows/gti-backup-rescue-iso.yml` builds the image on a temporary GitHub-hosted Linux runner. It does not use the user's computer or USB device. The resulting ISO and SHA-256 file are uploaded as a workflow artifact.

## Local build (optional)
On Debian 13 amd64:
```sh
sudo apt update
sudo apt install -y live-build debootstrap xorriso
sudo ./build.sh
```

## Important status
A successful build and artifact upload do not prove that the image boots on every machine. Before using it with real disks, test BIOS, UEFI and Ventoy boot in a disposable virtual machine. Gate 1 is inventory-only. Backup and cloning remain out of scope.
