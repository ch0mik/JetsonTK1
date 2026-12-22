# Jetson TK1 OS Factory

**English** | [Polski](README.pl.md)

This repository builds two experimental Debian 12 (`armhf`) systems for the
NVIDIA Jetson TK1. Each factory runs on GitHub-hosted Ubuntu runners and
publishes separate boot media and root filesystem (rootfs) images. U-Boot
loads the kernel from SD, eMMC or the network. Live SD runs entirely from
the card. The other images use the first SATA partition (`/dev/sda1`) as `/`.

## Available variants

| Variant | Kernel and graphics | Compute support | Notes |
| --- | --- | --- | --- |
| **NVIDIA** | L4T 21.8 kernel 3.10.40 and Tegra libraries | CUDA 6.5; no OpenCL | XFCE over HDMI via fbdev, no accelerated X11; old, unsupported kernel |
| **Mainline** | Linux 6.12 LTS, Nouveau and Mesa | No CUDA or OpenCL | Modern kernel and lower GPU performance |

Choose **NVIDIA** for applications that require CUDA 6.5. Choose **Mainline**
for newer USB drivers, wireless networking and containers. Both variants
support all the methods below. Use files from the same variant and release
so the modules on the SSD match the kernel.

### Which image should I download?

| Situation | Preparation | Required on subsequent boots |
| --- | --- | --- |
| Run without an SSD | [Persistent Live SD](#persistent-live-sd) with `*-live-sd.img.xz` | SD card only. No swap. |
| Debian on internal eMMC | [Install from Live SD](#install-from-the-live-desktop) to an existing ext4 APP partition | Keep Live SD for BOOT. No swap. |
| Blank SSD, no USB or network | [Full installer SD](#installing-from-one-sd-card) with `*-installer-full-sd.img.xz` | Same SD card and SSD. Keeps a recovery image by default. |
| Installation from a USB drive | [USB installer SD](#offline-installation-from-usb) with `*-installer-sd.img.xz` and a FAT32 USB drive with `*-rootfs.ext4.xz` | Same SD card and SSD. Remove USB. |
| SSD already has a matching rootfs | [Standard SD](#preparing-boot-media) with `*-boot-sd.img.xz` | SD and SSD. No USB installer menu. |
| Manual SSD setup on Linux | [Write rootfs to the first SSD partition](#preparing-the-sata-rootfs) and `*-boot-sd.img.xz` to the whole SD card | SD and SSD |
| Existing SD or eMMC boot partition | Write `*-boot.ext2.xz` to that partition or extract `*-boot-files.tar.xz` at its root. Prepare the SSD too. | SSD and the selected boot partition. SD is optional when booting from eMMC. |
| PXE network boot | Extract `*-pxe.tar.xz` on the TFTP server. Prepare the SSD manually or use the HTTP/HTTPS installer. | SSD and TFTP server on each PXE boot |

**Only `installer-full-sd` includes the compressed rootfs.** Debian runs
from the SSD after installation. If you see
`ALERT! /dev/sda1 does not exist`, run `cat /proc/partitions` and `blkid`
at the initramfs prompt. If the entire disk is missing, check SATA power and
cabling. If the disk appears, check its first partition.

### Minimum SD card capacity

The same sizing rules apply to **NVIDIA** and **Mainline**. With the default
512 MiB `BOOT` partition, choose a card according to the installation method.

| Boot method | Required space | Recommended SD card |
| --- | --- | --- |
| Live SD (`*-live-sd.img.xz`) | 14,849 MiB by default. Check actual capacity on 16 GB cards. | **32 GB or larger** |
| Normal boot (`*-boot-sd.img.xz`) | 514 MiB on the whole card | **1 GB or larger** |
| USB installation (`*-installer-sd.img.xz`) | 514 MiB on the whole card. The USB drive holds the rootfs. | **1 GB or larger** |
| SD-only installation (`*-installer-full-sd.img.xz`) | 513 MiB plus `TK1RECOVERY`, which varies by variant and release | **4 GB or larger** |
| Existing SD partition (`*-boot.ext2.xz`) | At least 512 MiB on the boot partition | **1 GB or larger** |
| Copying files to SD (`*-boot-files.tar.xz`) | Free space for the extracted files. A 512 MiB partition is recommended. | **1 GB or larger** |
| eMMC or PXE boot | No SD card required | — |

For the full installer, **4 GB is a recommendation**. The exact minimum for
each release is the uncompressed image size. Run `xz -l *.img.xz` and check
the `Uncompressed` column. To keep the recovery image and create a separate
`TK1DATA` partition, allow at least 64 MiB of additional space on the card.

### Included software and drivers

Both variants include Debian 12, XFCE, SSH, DHCP, a serial console and Docker CE.
Open GParted from the XFCE menu to inspect partitions. Use XFCE Task Manager
or `htop` to monitor processes, CPU and RAM.

Use the NetworkManager panel applet for Wi-Fi or run `sudo nmtui` in a
terminal. Check adapters with `nmcli device status` and radio blocks with
`rfkill list`. Ethernet stays under systemd-networkd. Both images include
Debian non-free firmware for Realtek, Atheros, Broadcom, Intel, Marvell
Libertas and ZD1211 adapters. Each adapter also needs a kernel driver.

Each build uses the same primary kernel for Live, installers, SATA and PXE.
NVIDIA builds `3.10.40-tk1-custom` from [L4T R21.8 sources](https://developer.nvidia.com/linux-tegra-r218)
with GCC 4.9.4 on x86-64. The SD menu also offers **NVIDIA stock L4T - recovery**
with its own modules and initramfs. This entry boots Live on a Live card
and expects SATA on a standard boot or installer card.

Mainline starts Docker with `overlay2`. Custom NVIDIA adds the devices
cgroup, bridge and veth. Its image selects legacy iptables because L4T 3.10
does not support Debian's nft backend. Docker starts at boot with `vfs`.
The stock recovery kernel lacks the devices cgroup and cannot start the engine.
Check it with `systemctl status docker.service docker.socket` and `sudo docker info`.
Pulling images still requires a network link, DHCP route and working DNS.

Both primary kernels include AX.25 with DAMA slave, NET/ROM, ROSE, MKISS,
6PACK, BPQ Ethernet, TUN/TAP, serial PPS, USB audio and common USB serial
adapters. Check with `sudo modprobe ax25`, `sudo modprobe mkiss` and
`sudo modprobe pps-ldisc`. For a compatible GPS receiver, use `ldattach PPS`
on its dedicated serial port and `ppstest` on the resulting PPS device.
Keep the TK1 console port free. Mainline also includes drivers for common
Realtek Wi-Fi adapters, USB storage, USB audio, USB serial adapters and RTL2832U
devices used as RTL-SDR receivers.

For HAMNET networks, the mainline kernel supports native 802.11s Wi-Fi mesh,
BATMAN-adv (BATMAN IV/V, BLA, DAT and multicast optimisation), and 802.1Q VLANs.
The image also includes `batctl`. Check that the adapter advertises `mesh point`
mode before building a node:

```bash
iw list
```

Example setup (select frequency and channel width according to your licence,
band plan, and local HAMNET configuration):

```bash
frequency_mhz=2412  # replace according to the local HAMNET band plan
sudo iw phy phy0 interface add mesh0 type mp
sudo ip link set mesh0 up
sudo iw dev mesh0 mesh join HAMNET freq "$frequency_mhz" HT20
sudo modprobe batman-adv
sudo batctl meshif bat0 interface add mesh0
sudo ip link set bat0 up
```

Not every Realtek chipset and firmware supports mesh mode or concurrent
station/mesh interfaces; the capabilities reported by `iw list` are decisive.

### Callsign

The default AX.25 callsign is the neutral `N0CALL`. It is stored in
`/etc/default/tk1-hamradio` and as the `radio` port callsign in
`/etc/ax25/axports`. To change it after installation, run on the Jetson:

```bash
new_callsign=SQ7MRU  # enter your callsign here instead of N0CALL
sudo tk1-set-callsign "$new_callsign"
cat /etc/default/tk1-hamradio
cat /etc/ax25/axports
```

The base callsign may contain up to six characters, with an optional SSID from
`-0` to `-15`, for example `SQ7MRU-7`. Reattach the KISS port or restart AX.25
services after changing it. `MESH_ID=HAMNET` remains common to all mesh nodes
and should not be replaced with an individual callsign.

An RTL2832U tuner can be controlled by the kernel DVB-T stack or directly by
`librtlsdr`, but not by both at once. Kernel DVB-T is the default. Switch modes
with:

```bash
sudo tk1-rtl2832-mode sdr  # rtl_test, rtl_fm, rtl_tcp, etc.
sudo tk1-rtl2832-mode dvb  # restore kernel DVB-T
tk1-rtl2832-mode status
```

SDR mode blacklists `dvb_usb_rtl28xxu`, `rtl2832_sdr`, `rtl2832` and `rtl2830`.
Reconnect the tuner after switching. The construction
`sudo echo ... > /etc/modprobe.d/...` is incorrect because the redirection does
not run under `sudo`; use `sudo tee` when configuring this manually.

> [!WARNING]
> These hybrid images are not official NVIDIA or Debian releases. In
> particular, NVIDIA's Ubuntu 14.04-era graphics userspace and current Debian
> packages may have ABI incompatibilities. Treat a successful workflow as a
> build validation, not proof that graphics, CUDA or Docker work on hardware.

## Running a factory

Open **Actions** and select one of the manually dispatched workflows:

- **Jetson TK1 OS Factory - NVIDIA L4T** builds L4T 21.8 and CUDA 6.5.
- **Jetson TK1 OS Factory - Mainline** builds the selected 6.12.x kernel; the
  default is `6.12.123`.

The inputs control initial root filesystem size, optional Release tag and whether a
GitHub Release is created. With release publishing disabled, results remain
available as a workflow artifact for 14 days. A normal build produces:

```text
jetson-tk1-<variant>-debian12-boot-sd.img.xz
jetson-tk1-<variant>-debian12-installer-sd.img.xz
jetson-tk1-<variant>-debian12-installer-full-sd.img.xz
jetson-tk1-<variant>-debian12-live-sd.img.xz
jetson-tk1-<variant>-debian12-boot.ext2.xz
jetson-tk1-<variant>-debian12-rootfs.ext4.xz
jetson-tk1-<variant>-debian12-boot-files.tar.xz
jetson-tk1-<variant>-debian12-pxe.tar.xz
jetson-tk1-<variant>-debian12-manifest.txt
SHA256SUMS
```

### Using the generated files

For normal distribution, keep these files as GitHub Release assets. A workflow
artifact is the temporary copy used between jobs and for builds where Release
publishing is disabled. GitHub Packages is not used because it accepts package
manager formats and Docker/OCI images, not raw disk or filesystem images.

If downloaded from **Actions**, extract the artifact ZIP first. If downloaded
from **Releases**, put all files from one release in the same directory. Then
verify them before writing anything to removable media:

```bash
sha256sum -c SHA256SUMS
```

Choose one boot method. The full SD image already contains the rootfs file.

| Generated file | Purpose and next step |
| --- | --- |
| `*-rootfs.ext4.xz` | Copy to USB for offline installation or write to the SATA SSD partition `/dev/sda1`. |
| `*-installer-sd.img.xz` | SD card with a USB installer menu and normal SATA boot. |
| `*-live-sd.img.xz` | Persistent Debian on SD with a writable rootfs. No SSD or installer required. |
| `*-installer-full-sd.img.xz` | Self-contained SD installer, recovery image and normal SATA boot. |
| `*-boot-sd.img.xz` | Boot files on SD; root filesystem stays on SATA at `/dev/sda1`. Requires the SSD. Write to the whole card. |
| `*-boot.ext2.xz` | Write it to an existing dedicated boot partition; it replaces that partition. |
| `*-boot-files.tar.xz` | Non-destructive alternative: extract the boot files onto an already formatted boot partition. |
| `*-pxe.tar.xz` | TFTP tree with separate normal-boot and SATA rootfs installer menu entries. |
| `*-manifest.txt` | Build metadata for identification and troubleshooting; do not flash it. |
| `SHA256SUMS` | Checksums for verifying every generated file. |

### Persistent Live SD

Choose `jetson-tk1-nvidia-debian12-live-sd.img.xz` or
`jetson-tk1-mainline-debian12-live-sd.img.xz`. Verify SHA256SUMS and check
the uncompressed size with `xz -l`. **Writing the image erases the entire card.**
Use an XZ-aware imager, insert the card and boot it through U-Boot.

The first partition holds BOOT (ext2, 512 MiB by default) at `/boot/uboot`.
The second holds TK1LIVE (ext4), selected by UUID. Debian saves changes
on the card. First boot grows partition 2 and ext4 to use the remaining space.
If the kernel needs a reboot to reload the partition table, restart once.
Live setup leaves SATA and eMMC untouched. It enables no swapfile, swap
partition or zram. With 2 GB RAM, avoid memory-heavy jobs.

The Live SD console account is `debian` with password `debian`. The Live image
does not force a password change during login. After reaching the shell, run
`passwd` to set a private password. Live SD boots without waiting for Ethernet.
SSH is disabled on Live SD. To enable it after changing the password, run
`sudo systemctl enable --now ssh`. The first service start generates host keys.

On either image, log in as `debian` at the local HDMI console and run
`startx` to open XFCE. The UART remains available for diagnostics. The
system boots to a text console and returns there when you log out of XFCE.
Connect the monitor before boot. Mainline uses Nouveau/Mesa and libinput
with automatic mode selection. NVIDIA uses the TK1 HDMI framebuffer
`/dev/fb1` with a preferred mode of 1280×720. The L4T 21.8 X driver rejects
Bookworm's Xorg video ABI 25.2, so the desktop uses the fbdev driver with
GLX disabled. On NVIDIA, `debian` belongs to `video` for CUDA device access.

On the tested TK1, the CUDA driver detected the GK20A and a 4 KiB
host-to-device round trip passed. A separate `cuMemsetD8` test returned
success but read back different bytes after synchronization. Verify your
workload before relying on CUDA results.

Check that `/` is on SD, the growth service succeeded and swap is empty.
For SATA diagnostics use `lsblk`, `sudo fdisk -l`, `lsscsi`, `smartctl` or `hdparm`.

```sh
findmnt /
lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,MOUNTPOINT
systemctl status tk1-grow-rootfs.service
swapon --show
```

On a freshly written card U-Boot defaults to **Debian 12 Live SD** after 10 seconds.
If HDMI shows no menu, use the serial console (115200 8N1).
For a panic at `run-init`, select **Live SD - diagnostic shell before run-init**.
Check `cat /proc/cmdline`, `cat /proc/mounts` and `ls -l /root/sbin/init`.
Type `exit` to resume boot.

#### Install from the Live desktop

On either Live image, open **Install to SATA or eMMC** in XFCE or run
`tk1-install` as `debian`. Press Enter to cancel. Both targets require typed
confirmation and keep the SD card for BOOT and Live recovery. Back up the
target and stop applications before copying. **SATA erases the entire SSD.**

For eMMC, run `sudo tk1-install-to-emmc --check` first. The installer requires
one internal eMMC with unmounted GPT partition 1 named `APP`, a clean ext4
filesystem with a unique UUID and enough space for Live data plus 1 GiB.
Run `sudo tk1-install-to-emmc` and type the displayed `INSTALL-EMMC` phrase.
It creates a new `/tk1-debian` directory on APP and refuses to replace it.
It leaves the partition table, existing OS and bootloader in place. No swap
is created. After a successful copy, restart with SD inserted. The default
entry mounts the directory as `/` using initramfs. Select Live SD manually
if boot fails. Check `findmnt /` and `swapon --show`. This path is experimental.

#### Copy a running Live SD system to SATA

Both Live images include `tk1-install-to-sata`. Power off before attaching
the SSD to the SATA port. Boot Live and inspect the target without writing.

```sh
sudo tk1-install-to-sata --check
```

Verify the model, serial number and capacity. The command requires one unused
native SATA disk and skips USB, SD and eMMC. **Confirmation erases every
partition on the selected SATA disk.** Back up the disk and stop containers,
databases and other writers. The copy runs on a live filesystem without
a snapshot. Then run the installer.

```sh
sudo tk1-install-to-sata
```

Enter the exact confirmation shown for the device, e.g. `ERASE-SATA /dev/sda`.
The installer creates GPT and one full-size ext4 partition and copies the
running system, packages, accounts, SSH keys, settings and user data. It skips
other mounted filesystems and the contents of `/tmp` and `/run`. It writes a
fresh SSD `/etc/fstab`. Reapply any custom mounts. If the kernel supports swap
and at least 6 GiB remains free after copying, the SSD gets a 4 GiB `/swapfile`.

After success, leave the SD card inserted and run `sudo reboot`.
After migration **Debian 12 SATA** is the default. The initramfs waits up to
10 seconds for the installed SSD UUID. If it is absent, Live SD boots without swap.
Select **Debian 12 Live SD** within 10 seconds to force SD boot with the SSD
connected, if the SSD is detected but fails to boot, or if the kernel versions
differ. Automatic fallback uses the SATA entry's kernel and initramfs.
Both systems share BOOT.
Later data changes stay on their respective drives. Verify with `findmnt /`
and `swapon --show`.

### Installing from one SD card

You need a TK1 with working U-Boot, an SD card and a SATA SSD. Choose
**one** file from a release that includes the full installer.

| Variant | File to flash to the entire card |
| --- | --- |
| NVIDIA | `jetson-tk1-nvidia-debian12-installer-full-sd.img.xz` |
| Mainline | `jetson-tk1-mainline-debian12-installer-full-sd.img.xz` |

1. Back up the SD card and SSD. Check the download against `SHA256SUMS`.
   Write the image to the whole card with an XZ-aware imager. **This erases
   the card.** Size the card for the uncompressed image (check with `xz -l`).
   Decline any Windows prompts to format the resulting partitions.
2. Insert the card, connect the SSD and disconnect other USB storage. Start
   the TK1. Select **INSTALL from SD - ERASE SATA SSD** in U-Boot within
   10 seconds. The default attempts to boot the SSD. Use a serial console
   at 115200 8N1 if the menu is unavailable on HDMI.
3. The installer mounts `TK1RECOVERY` read-only and checks the compressed
   rootfs against the SHA-256 stored in the menu on `BOOT`. Check the
   displayed SSD model and capacity. Choose the eventual SD layout.
4. **Typing `ERASE-SATA` authorizes erasing the entire SATA disk.** The
   installer creates a GPT with one partition, decompresses the rootfs onto
   it, checks ext4 and expands it. Press Enter when prompted. Leave the SD
   card inserted and allow the default entry to start Debian.

```mermaid
flowchart TD
  A["Full SD image"] --> B["U-Boot on eMMC reads BOOT"]
  B --> C{"Menu selection"}
  C -->|Default| D["Debian on SSD"]
  C -->|Install from SD| E{"One source, one SSD and valid checksum?"}
  E -->|No| F["Stop before writing the SSD"]
  E -->|Yes| G["Choose SD layout"]
  G --> H{"Entered ERASE-SATA?"}
  H -->|No| F
  H -->|Yes| I["Write rootfs to SSD and reboot"]
  I --> D
  D --> J{"Successful boot and matching card?"}
  J -->|No| K["No automatic changes to SD partitions"]
  J -->|Yes| L["Apply the chosen layout"]
```

#### If boot stops at `/dev/sda1 does not exist`

Normal boot waits for an installed system and leaves the partition table
alone. In the initramfs shell, check the selected menu entry and disks.

```sh
cat /proc/cmdline
cat /proc/partitions
dmesg | grep -Ei 'ata[0-9]|ahci|scsi|sd[a-z]'
```

The initramfs also displays a disk inventory before checking the installer
target and again on boot failure. Run `tk1-disks` to repeat it or `fdisk -l`
for partition details. Older images may lack these two commands.

- If SATA reset fails and the SSD is absent, power off and check SSD power,
  the SATA cable and the drive. A USB drive can also appear as `sda`.
  The SD partitions `mmcblk1p1` and `mmcblk1p2` belong to the card.
- If the SSD is present and blank, select **INSTALL from SD - ERASE SATA SSD**
  on the full installer card. Look for `tk1_sd=nvidia` or `tk1_sd=mainline`
  in the kernel arguments. The USB installer uses `tk1_usb=` instead.
  Both offline installers create the first partition after confirmation.
  The rootfs image already contains ext4. No manual formatting is needed.
- If the SSD should contain data, **do not confirm erasure**. Check the
  disk identity and existing partitions before attempting recovery.

#### Two SD layouts after installation

| Choice before writing the SSD | What happens once Debian starts |
| --- | --- |
| **Enter** (recommended) | Keeps `TK1RECOVERY` on partition 2. Creates partition 3, `TK1DATA`, if at least 64 MiB remains unallocated. |
| **`ERASE-RECOVERY`** | Extends partition 2 to the end of the card and **formats it**, deleting the local installer. The menu retains SSD boot, USB installation and the rescue shell. |

```mermaid
flowchart TB
  SD["Newly flashed SD card"] --> P1["p1 BOOT · ext2 · 512 MiB"]
  SD --> P2["p2 TK1RECOVERY · ext4 · rootfs.ext4.xz"]
  P1 --> BOOT["Always mounted at /boot/uboot"]
  P2 -->|Enter| KEEP["Keep p2 for reinstallation"]
  KEEP --> P3["p3 TK1DATA in remaining space"]
  P2 -->|ERASE-RECOVERY| DATA["p2 TK1DATA replaces recovery"]
  P3 --> M["/mnt/sdcard"]
  DATA --> M
  SSD["SATA SSD"] --> ROOT["sda1 ext4 · / and /swapfile"]
```

The compressed rootfs determines the size of `TK1RECOVERY`. It also holds
`SHA256SUMS` and `manifest.txt`. Recovery restores the release image without
any later user files. On reinstall, an existing third partition disables
the erase-recovery option. The service reuses a recognized `TK1DATA` without
formatting it. An unknown third partition stops SD setup.

#### Checking completion

Once Debian reaches `multi-user.target` and swap setup finishes, a timer
starts `tk1-finalize-sd.service`. It checks the root device, physical SD
identity (CID), build ID and partition layout. Conversion also rechecks
the rootfs checksum. Keep power connected. The service registers `TK1DATA`
by UUID in `fstab`, sets the menu timeout to 3 seconds and renames
`/boot/tk1-sd-pending` to `/boot/tk1-sd-done`. Swap stays on the SSD under
the conditions described below.

```bash
journalctl -b -u tk1-finalize-sd.service
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS
findmnt --mountpoint /mnt/sdcard
ls /boot/tk1-sd-*
```

If Debian fails to boot, recovery remains on the card. If SD setup is
interrupted, inspect the log and partition layout before restarting.
The system retries at boot while the pending marker exists. After conversion
to DATA, reinstall using USB with the matching rootfs or back up the card
and reflash the full SD image.

### Offline installation from USB

For NVIDIA, download these two files from the same release.

| Medium | File | How to write it |
| --- | --- | --- |
| SD | `jetson-tk1-nvidia-debian12-installer-sd.img.xz` | Flash the whole card. This erases its previous contents. |
| USB | `jetson-tk1-nvidia-debian12-rootfs.ext4.xz` | Copy as a file onto FAT32. |

For Mainline, replace `nvidia` with `mainline` in both names. NVIDIA release
`r9` predates the installer SD. The SHA-256 in the installer menu must match
the USB file even when filenames stay the same between releases.

1. Write `*-installer-sd.img.xz` to the whole SD card with an XZ-aware imager.
   The standard `*-boot-sd.img.xz` has no installer menu.
2. Use a FAT32 USB partition labelled `TK1INSTALL`. Copy the matching
   `*-rootfs.ext4.xz` from the **same build** to its top level without renaming
   or decompressing it. The compressed file must be smaller than 4 GiB.
3. Boot with the card, USB drive and SATA SSD connected. Select **INSTALL from
   USB** in U-Boot. The default boots the existing system. Use a serial console
   if the menu is unavailable on HDMI.
4. The installer looks for exactly one SATA disk and one USB partition labelled
   `TK1INSTALL`. It mounts USB read-only. The SSD may appear as `/dev/sdb`
   during installation. Check the SATA model and size. **Typing `ERASE-SATA` destroys
   all data on that disk.** The installer verifies SHA-256 before partitioning,
   creates one GPT partition and expands ext4. Skip manual SSD preparation.
5. When prompted, remove USB and leave the installer SD inserted for normal
   boot. The SSD should now be `/dev/sda`. The first boot provisions `/swapfile`
   on the SSD subject to the free space and kernel requirements below.

### What stays on the SD card after installation?

**Leave the installer card in the Jetson.** When prompted, unplug USB and
press Enter. There is no need to flash `*-boot-sd.img.xz` afterwards. U-Boot
on eMMC stays unchanged. The menu waits 10 seconds on the first restart.
Once Debian mounts the matching card, `tk1-boot-menu.service` shortens the
timeout to 3 seconds for subsequent boots.

| Installer SD menu entry | Action |
| --- | --- |
| `Debian 12` | Default entry. Loads the kernel, initramfs and DTB from SD and starts Debian on the SSD. |
| `Previous - Debian 12` | After an update, boots the previous set of boot files with the same system on the SSD. |
| `INSTALL from USB - ERASE SATA SSD` | Reinstallation requires the USB drive, a matching checksum and the `ERASE-SATA` confirmation. |
| `Rescue shell` | Opens an initramfs shell before mounting the root filesystem. |

All three SD images have a 512 MiB ext2 partition labelled `BOOT` by default.
U-Boot resolves paths relative to this partition. In Debian, `/boot` belongs
to the SSD and the SD partition mounts **at `/boot/uboot`**.

| Path in Debian | Medium and purpose |
| --- | --- |
| `/`, `/boot`, `/lib/modules` | SSD, operating system and kernel modules |
| `/swapfile` | SSD, 4 GiB file if at least 6 GiB is free and the kernel supports swap |
| `/boot/uboot/boot/zImage`, `/boot/uboot/boot/initrd.img` | SD, original kernel and initramfs for installation and rescue |
| `/boot/uboot/boot/tegra124-jetson-tk1.dtb` | SD, device tree |
| `/boot/uboot/boot/extlinux/extlinux.conf` and `/boot/uboot/extlinux/extlinux.conf` | SD, menu copies for both U-Boot search paths |

Check which devices Debian uses after boot.

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS
findmnt -T /boot
findmnt --mountpoint /boot/uboot
swapon --show
```

The `nofail` option in `fstab` lets Debian continue if mounting the SD card
fails. U-Boot still needs the card earlier to load the kernel.

### Updating the kernel and booting the previous version

Debian runs `tk1-sync-boot` after rebuilding the initramfs. On all SD images
the script checks the build ID, matching menu copies and files for the kernel
version. It requires an ARM zImage at `/boot/vmlinuz-<version>`,
`/boot/initrd.img-<version>`, a TK1 DTB and `/lib/modules/<version>`.
Copying a file to `/boot` alone does not trigger synchronization.

The script writes changed files to an unused directory from `tk1-a` through
`tk1-e` under `/boot/uboot/boot`. After migration, Live and SATA can each
retain a previous kernel. The script compares the copies before switching
both menus. The original installer files stay on the card. If an update fails
to boot, select **Previous**. Keep the previous kernel's modules on the corresponding rootfs.
This selection applies to one boot and does not roll back Debian.

After manual changes or a skipped update while the card was absent, check
the mount and specify which kernel version to make the default.

```bash
findmnt --mountpoint /boot/uboot
ls /lib/modules
sudo tk1-sync-boot "$(uname -r)"  # example for the currently running kernel
```

The script skips eMMC, cardless PXE and cards from other builds. Existing
128 MiB cards do not grow automatically. To use these features, prepare
the card and rootfs from the same new release.

### Building locally

The same artifacts can be built on a 64-bit Debian or Ubuntu host. The script
checks required packages, installs missing ones with `apt`, enables ARM QEMU
emulation, builds the rootfs and kernel, and verifies the result like the
GitHub Actions workflows. It needs `sudo`, internet access, loop mounts and
about 25 GiB of free space.

```bash
# Linux 6.12.123 + Nouveau
bash ./scripts/build-local.sh mainline

# NVIDIA L4T 21.8 + CUDA 6.5
bash ./scripts/build-local.sh nvidia
```

Results are written to `release/mainline/` or `release/nvidia/`. Options can be
overridden, for example:

```bash
bash ./scripts/build-local.sh mainline \
  --kernel-version 6.12.123 \
  --rootfs-size-mib 14336 \
  --jobs 8 \
  --keep-work
```

Run `bash ./scripts/build-local.sh --help` for all options. Do not run it from Git
Bash or directly on Windows; use native Linux or a virtual machine with loop
mount support. WSL can work only when its environment permits `binfmt_misc`,
chroot and loop-device mounts.

The boot files archive contains `boot/zImage`, initramfs,
`tegra124-jetson-tk1.dtb` and `boot/extlinux/extlinux.conf`. L4T's board-specific
`tegra124-jetson_tk1-pm375-000-c00-00.dtb` is published under that common DTB
name. The configuration uses `root=/dev/sda1 rootwait`; the NVIDIA variant also
retains L4T's required Tegra memory and board arguments. Source downloads are
checksum-checked; the L4T value comes from NVIDIA's official R21.8 release hash
list.

## Bootloader requirement

The image intentionally does **not** overwrite the Jetson bootloader. The TK1
must already have U-Boot capable of reading an ext2 boot partition and an
extlinux configuration from SD. The approach follows the board assumptions in
[RobertCNelson/netinstall](https://github.com/RobertCNelson/netinstall/blob/master/hwpack/tegra124-jetson-tk1.conf),
which expects the bootloader in onboard flash. If the board only boots the
factory NVIDIA installation, install a suitable TK1 U-Boot first, for example
with NVIDIA's
[tegra-uboot-flasher-scripts](https://github.com/NVIDIA/tegra-uboot-flasher-scripts).
The newer U-Boot installed with the procedure in
[SQ7MRU's Jetson TK1 guide](https://sq7mru.blogspot.com/2017/04/u-boot-kompilacja-i-instalowanie.html)
uses that flasher and is suitable for these images. The boot artifact contains
both `/boot/extlinux/extlinux.conf` and `/extlinux/extlinux.conf`, so it covers
the standard U-Boot distro-boot search prefixes.

Before the first boot, use the serial console (115200 8N1) to verify that the
SD interface is present in `mmc list` and included in `printenv boot_targets`.
U-Boot only reads the kernel, initramfs and DTB from SD/eMMC; it does not need
to understand the SATA filesystem. Linux mounts the SSD later as `/dev/sda1`.

## Preparing the SATA rootfs

**Skip this section after SD, USB or PXE installation.** These manual SSD
preparation commands can overwrite the installed system. Download `*-rootfs.ext4.xz` and
`SHA256SUMS` from the same Release.

You can use a single `/dev/sda1` partition and skip to the existing partition
instructions below. For a dedicated swap partition, the following example
uses a large `/dev/sda1` and 2 GiB of swap on `/dev/sda2`. Swap helps with 2 GB RAM,
especially with Docker. The image sets `vm.swappiness=10`, so normal operation
prefers RAM and limits unnecessary SSD writes. Create the layout on a Linux
host (replace `/dev/sdX` only after verifying the target disk):

```bash
disk=/dev/sdX
lsblk -d -o NAME,SIZE,MODEL,SERIAL,TRAN
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$disk"

# Stop if either target partition is mounted.
if findmnt -rn -S "${disk}1" >/dev/null || \
   findmnt -rn -S "${disk}2" >/dev/null; then
  echo "target SSD is mounted; unmount it before continuing" >&2
  exit 1
fi

end_mib=$(( $(sudo blockdev --getsize64 "$disk") / 1024 / 1024 ))
swap_start_mib=$(( end_mib - 2048 ))
sudo parted --script "$disk" mklabel gpt
sudo parted --script "$disk" unit MiB \
  mkpart rootfs ext4 1 "$swap_start_mib" \
  mkpart swap linux-swap "$swap_start_mib" 100%
sudo partprobe "$disk"

grep 'rootfs\.ext4\.xz$' SHA256SUMS | sha256sum -c -
xzcat jetson-tk1-mainline-debian12-rootfs.ext4.xz | \
sudo dd of="${disk}1" bs=4M iflag=fullblock oflag=direct status=progress
sudo e2fsck -f "${disk}1"
sudo mkswap -L swap "${disk}2"
sync
```

If the SSD already has a sufficiently large `/dev/sda1` and optional
`/dev/sda2`, do not recreate its partition table. On the Jetson rescue system,
place the downloaded files on another filesystem and use:

```bash
grep 'rootfs\.ext4\.xz$' SHA256SUMS | sha256sum -c -
if findmnt -rn -S /dev/sda1 >/dev/null; then
  echo "/dev/sda1 is mounted; refusing to overwrite it" >&2
  exit 1
fi
xzcat jetson-tk1-mainline-debian12-rootfs.ext4.xz | \
  sudo dd of=/dev/sda1 bs=4M iflag=fullblock oflag=direct status=progress
sudo e2fsck -f /dev/sda1
# Only if /dev/sda2 is reserved for new swap and its contents can be erased:
# sudo mkswap -L swap /dev/sda2
sync
```

`*-rootfs.ext4.xz` is a filesystem image, not a whole-disk image. Always write
it to `/dev/sda1` (or `${disk}1` on the preparation host), **never to
`/dev/sda` or `${disk}`**. After this step, PXE can load the boot files over
TFTP and Linux will mount the prepared SSD as its root filesystem.

The root filesystem is labelled `rootfs`, but the kernel command line
intentionally selects it as `/dev/sda1`. Manual and PXE installations support
an optional partition labelled `swap`. The SD and USB installers remove this entry
from `fstab` and leaves one partition on the SSD. The generated rootfs is at
least 14 GiB. On first boot, `tk1-grow-rootfs.service` expands its ext4
filesystem to fill `/dev/sda1`; it does not alter the partition table. A weekly
`fstrim.timer` is enabled for SSD maintenance.

After expansion, `tk1-setup-swap.service` checks for active swap at boot.
If `fstab` lists `LABEL=swap`, it also looks for a device with this label.
If neither check finds swap and at least 6 GiB is available,
it creates a 4 GiB `/swapfile` (mode `0600`), activates it and adds it to
`/etc/fstab`. Existing files and entries are preserved. If space is low or
the kernel lacks swap support, boot continues without creating the file.

## Preparing boot media

For a dedicated SD card, write the complete boot-only image to the whole card:

```bash
xzcat jetson-tk1-mainline-debian12-boot-sd.img.xz | \
  sudo dd of=/dev/mmcblkX bs=4M iflag=fullblock oflag=direct status=progress
sync
```

This creates an MBR and a 512 MiB ext2 partition labelled `BOOT`. For an
existing SD/eMMC layout, do **not** overwrite the whole device. Write
`boot.ext2.xz` only to a suitably sized boot partition, or extract
`boot-files.tar.xz` into its mounted filesystem:

```bash
sudo mount /dev/mmcblkXp1 /mnt/boot
sudo tar -xJf jetson-tk1-mainline-debian12-boot-files.tar.xz -C /mnt/boot
sync
sudo umount /mnt/boot
```

Double-check every device path. `dd` against the wrong SSD, SD card or eMMC
partition destroys its existing contents.

## PXE/TFTP network boot and rootfs installation

An artifact published as a GitHub Release provides three PXE menu entries:

- **Boot Debian 12 from existing SATA `/dev/sda1`** — normal default boot;
- **INSTALL rootfs from GitHub HTTPS (DESTRUCTIVE)** — downloads directly from
  the matching GitHub Release;
- **INSTALL rootfs from local HTTP (DESTRUCTIVE)** — downloads from the local
  `${serverip}:8080` server.

TFTP delivers the kernel, initramfs, DTB and menu. The large
`rootfs.ext4.xz` can come from GitHub HTTPS or local HTTP and is streamed
through `xz | dd` with retries and SHA-256 checking. A build without Release
publishing only includes the local entry because no GitHub asset exists yet.

The example below uses an isolated provisioning network, server address
`192.168.50.1` and interface `enp3s0`. Adjust them for the server. Never start
a second DHCP service on a normal home or office network.

### Step 1: prepare the files

Always download the PXE archive and `SHA256SUMS` from the same Release, verify
the archive and extract it:

```bash
grep -- '-pxe\.tar\.xz$' SHA256SUMS | sha256sum -c -
sudo install -d -m 0755 /srv/tftp
sudo tar -xJf jetson-tk1-mainline-debian12-pxe.tar.xz -C /srv/tftp
find /srv/tftp -maxdepth 3 -type f -print
```

For local HTTP only, also download, verify and copy the rootfs:

```bash
grep -- '-rootfs\.ext4\.xz$' SHA256SUMS | sha256sum -c -
sudo install -m 0644 jetson-tk1-mainline-debian12-rootfs.ext4.xz /srv/tftp/
```

Use `nvidia` instead of `mainline` for the NVIDIA variant. The same directory
is served through TFTP and HTTP:

```text
/srv/tftp/
├── pxelinux.cfg/default
├── README-PXE.txt
├── pxe
├── jetson-tk1-mainline-debian12-rootfs.ext4.xz  # local HTTP only
└── jetson-tk1-mainline-debian12/
    ├── zImage
    ├── initrd.img
    ├── tegra124-jetson-tk1.dtb
    ├── manifest.txt
    └── rootfs.sha256
```

### Step 2: start DHCP and TFTP

The Jetson needs U-Boot with Ethernet, DHCP, TFTP and the `pxe` command.
`dnsmasq` provides a simple server for a dedicated interface:

```bash
sudo apt-get install dnsmasq python3
sudo ip address add 192.168.50.1/24 dev enp3s0
sudo ip link set enp3s0 up
```

Create `/etc/dnsmasq.d/jetson-tk1-pxe.conf`:

```ini
interface=enp3s0
bind-interfaces
dhcp-range=192.168.50.20,192.168.50.50,255.255.255.0,1h
dhcp-option=3
enable-tftp
tftp-root=/srv/tftp
dhcp-boot=pxe
log-dhcp
```

The empty `dhcp-option=3` avoids advertising a gateway on the isolated link, so
this configuration is intended for local HTTP installation. GitHub download
requires DHCP to provide a working gateway and DNS plus Internet access. If
DHCP already exists, do not start another server: configure its next-server or
option 66 for TFTP and boot filename or option 67 as `pxe`.

```bash
sudo dnsmasq --test
sudo systemctl restart dnsmasq
sudo journalctl -u dnsmasq -f
```

### Step 3: select the image source

**GitHub HTTPS:** do not start local HTTP. Ensure the Release is public and the
Jetson receives a gateway and DNS from DHCP and can reach `github.com`. Select
**INSTALL rootfs from GitHub HTTPS** in the menu. GitHub Actions embeds the
exact Release tag and asset URL in the PXE artifact. The Jetson RTC must hold a
valid date for TLS certificate verification; correct it or use local HTTP if
the installer reports an invalid clock.

**Local HTTP:** this also works without Internet. The recommended server is
defined by `docker/pxe-http/Dockerfile`; `compose.pxe-http.yml` mounts
`/srv/tftp` read-only. From the repository root, run:

```text
host: ${PXE_FILES_DIR:-/srv/tftp}  ->  container: /srv/files (read-only)
```

Dockerfile `ADD` or `COPY` is intentionally not used for artifacts: it would
bake the multi-gigabyte rootfs into an image layer and require rebuilding the
image after every file change. The bind mount exposes the host directory's
current contents.

```bash
PXE_FILES_DIR=/srv/tftp PXE_HTTP_BIND=192.168.50.1 \
  docker compose -f compose.pxe-http.yml up --build -d
docker compose -f compose.pxe-http.yml ps
curl --fail http://192.168.50.1:8080/healthz
curl --fail --head \
  http://192.168.50.1:8080/jetson-tk1-mainline-debian12-rootfs.ext4.xz
```

Select **INSTALL rootfs from local HTTP** in the menu. This simple server has
no authentication or encryption. Use it only on a trusted isolated network
and stop it after installation. TCP port 8080 must be reachable from the
Jetson. To follow logs and stop the container:

```bash
docker compose -f compose.pxe-http.yml logs -f pxe-http
docker compose -f compose.pxe-http.yml down
```

Without Compose, build and run the same Dockerfile directly:

```bash
docker build -t jetson-tk1-pxe-http:local docker/pxe-http
docker run --rm --name jetson-tk1-pxe-http \
  --read-only --tmpfs /tmp:size=16m,mode=1777 \
  --cap-drop ALL --security-opt no-new-privileges \
  -p 192.168.50.1:8080:8080 \
  -v /srv/tftp:/srv/files:ro \
  jetson-tk1-pxe-http:local
```

As a no-Docker fallback, use
`cd /srv/tftp && python3 -m http.server 8080 --bind 192.168.50.1`.

### Step 4: open the PXE menu on the serial console

Connect at 115200 8N1, interrupt U-Boot autoboot and run:

```text
=> help pxe
=> printenv pxefile_addr_r kernel_addr_r ramdisk_addr_r fdt_addr_r
=> setenv autoload no
=> dhcp
=> setenv bootfile pxe
=> pxe get
=> pxe boot
```

Select either **GitHub HTTPS** or **local HTTP** installation with the menu
keys. Both entries write `/dev/sda1`. The timeout starts normal boot, never the
installer. If `help pxe` or a load address is missing, update U-Boot. Some
distro-boot versions can also use `run bootcmd_pxe`. See the U-Boot
[PXE format and command documentation](https://docs.u-boot.org/en/stable/usage/pxe.html).

### Step 5: confirm the SSD write

The installer performs these operations in order:

1. downloads without writing and compares SHA-256 with the value embedded in
   the PXE menu;
2. displays `/dev/sda` and either preserves its partition table or, after the
   exact `ERASE-SDA` confirmation, creates GPT rootfs plus 2 GiB swap;
3. checks that `/dev/sda1` exists, is not mounted and is large enough;
4. requires `WRITE-SDA1`, downloads again and streams the image to the
   partition while also checking the second transfer's SHA-256;
5. runs `e2fsck`, initializes `/dev/sda2` as swap only when creating a new GPT,
   and offers to reboot.

Power or network loss during the write leaves an incomplete rootfs; start the
installer again. `ERASE-SDA` destroys all of `/dev/sda`, while normal mode
overwrites all of `/dev/sda1`.

### Step 6: boot the installed system

After reboot, run `pxe get` and `pxe boot` again or configure `boot_targets`.
Leave **Boot Debian 12 from existing SATA `/dev/sda1`** selected. TFTP supplies
the boot files and Linux mounts the new SSD rootfs. HTTP is not needed for
normal boot.

The initial console account is `debian` with password `debian`. Login over the
115200 baud serial console; the image forces a password change immediately.
SSH host keys are generated on first boot. Change credentials before exposing
the board to an untrusted network.

## Hardware acceptance checks

After first boot, check the common platform services:

```bash
systemctl --failed
ip address
swapon --show
cat /proc/sys/vm/swappiness
findmnt /
systemctl status tk1-grow-rootfs.service
journalctl -b -u tk1-setup-swap.service
# Mainline only
sudo docker run --rm hello-world
```

For NVIDIA, run `startx` from the local console and check HDMI output,
keyboard and mouse input in XFCE. Check compute support separately with
`nvcc --version` and a CUDA sample. GLX is disabled on this desktop.
NVIDIA never shipped supported GPU OpenCL for Jetson TK1; installing a
generic ICD loader would not add an OpenCL implementation. For mainline,
inspect `dmesg` for Nouveau firmware errors and run `glxinfo -B`. Mainline
requires firmware from Debian's `non-free-firmware` component.

## Repository layout and local validation

The two factories live in `.github/workflows/`. Reusable rootfs, NVIDIA and
image-building logic is in `scripts/`; the mainline Docker/Nouveau kernel
fragment is in `scripts/config/`.

Before pushing workflow changes, run:

```bash
actionlint .github/workflows/*.yml
shellcheck scripts/*.sh
git diff --check
```

Full builds need Linux, root privileges, QEMU user emulation, loop mounts,
network access and several gigabytes of free disk space, so GitHub Actions is
the supported build environment.

## Security and support status

The NVIDIA image deliberately combines an obsolete kernel and archived CUDA
packages with a modern userspace. It receives no current kernel security fixes,
and its CUDA repository no longer provides a modern trust chain. Do not use it
for an internet-facing production system. Review NVIDIA's L4T/CUDA license
terms before redistributing public Release artifacts.
