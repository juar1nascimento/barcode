#!/usr/bin/env python3
"""Read-only block-device inventory. Never mounts or writes to disks."""
import json
import subprocess
import sys

COLUMNS = "NAME,KNAME,PATH,TYPE,SIZE,MODEL,SERIAL,RO,RM,TRAN,FSTYPE,MOUNTPOINTS,PKNAME"

def main():
    try:
        result = subprocess.run(
            ["lsblk", "--json", "--bytes", "--output", COLUMNS],
            check=True, capture_output=True, text=True
        )
        tree = json.loads(result.stdout)
    except (OSError, subprocess.CalledProcessError, ValueError) as exc:
        print(f"Inventory failed: {exc}", file=sys.stderr)
        return 2

    print("GTI SESA BACKUP RESCUE — READ-ONLY INVENTORY")
    print("Kernel-reported metadata only; this is not a physical health certification.")
    print("=" * 78)

    def walk(devices):
        for item in devices:
            if item.get("type") == "disk":
                row = {
                    "device": item.get("path") or item.get("name"),
                    "model": (item.get("model") or "").strip() or "not reported",
                    "serial": (item.get("serial") or "").strip() or "NOT REPORTED",
                    "size_bytes": item.get("size"),
                    "transport": item.get("tran") or "not reported",
                    "removable": item.get("rm"),
                    "kernel_read_only": item.get("ro"),
                    "filesystems": item.get("fstype"),
                    "mountpoints": item.get("mountpoints") or [],
                    "parent": item.get("pkname"),
                }
                print(json.dumps(row, ensure_ascii=False))
            walk(item.get("children") or [])

    walk(tree.get("blockdevices") or [])
    print("=" * 78)
    print("No mount, repair, format, clone, or write operation was requested.")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
