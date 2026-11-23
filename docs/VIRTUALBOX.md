# Install AI Native OS in Oracle VirtualBox

This is the development image. The shell is root with no password. The
model that answers `aios ask` is the on-device SmolLM2 file in the
root filesystem. It does not call a cloud model.

The release is a pre-release. Download it from the GitHub release tagged
`v0.7.0-test`.

## What you downloaded

`AI-Native-OS.ova.xz` is a VirtualBox appliance. Import it with
**File → Import Appliance**. The machine is already set to:

- Type: Linux, version Linux (64-bit)
- 2 CPUs
- 4 GB RAM
- SATA / AHCI disk
- Intel PRO/1000 (e1000) network adapter
- VMSVGA graphics
- EFI enabled

`AI-Native-OS.vdi.xz` is only the disk. Use it when you want to create
the machine yourself.

On Windows, decompress either file with 7-Zip (https://www.7-zip.org/).
Right-click the `.xz` file and choose **7-Zip → Extract Here**. You
should end up with `AI-Native-OS.ova` or `AI-Native-OS.vdi`.

The release assets are the compressed files. Sizes and SHA256:

| File | Size | SHA256 |
| --- | --- | --- |
| `AI-Native-OS.vdi.xz` | 104,011,384 bytes | `fd1c009561b4c6f9d6b78e3f5745157dafe66b23830fdd02df50d8ed6709765a` |
| `AI-Native-OS.ova.xz` | 111,995,124 bytes | `e14c72a44aff5fa54a1de2bc5609a019b69cbf6377fca011e67b59ea344825a1` |

The uncompressed disk is 157,291,520 bytes (`AI-Native-OS.vdi`, SHA256 `b8cacd85a7520a2b3fcde4874087a003f8b75ca685706c2783e9a422536befc3`). The uncompressed appliance is 117,934,080 bytes (`AI-Native-OS.ova`, SHA256 `23b70f3b17b1c7906a30e4e647c6b496c82329fec89ae45199463cc9d887ccd0`).

In PowerShell:

```powershell
Get-FileHash .\AI-Native-OS.ova.xz -Algorithm SHA256
Get-FileHash .\AI-Native-OS.vdi.xz -Algorithm SHA256
```

The hash must match the release page.

## Import the appliance

1. Install Oracle VirtualBox 7.x from https://www.virtualbox.org/.
2. Decompress `AI-Native-OS.ova.xz`.
3. Open VirtualBox.
4. Choose **File → Import Appliance**.
5. Select `AI-Native-OS.ova` and click **Next**.
6. Leave the settings as imported (2 CPUs, 4096 MB RAM, EFI, SATA, e1000, VMSVGA) and click **Finish**.
7. Select the new machine and click **Start**.

The first screen is GRUB for one second, then the kernel, then a root
shell. There is no password prompt.

## New virtual machine with the existing disk

Use this when you have `AI-Native-OS.vdi` and not the appliance.

1. Decompress `AI-Native-OS.vdi.xz`.
2. In VirtualBox choose **Machine → New**.
3. Name: `AI Native OS`.
4. Folder: any folder you can write to.
5. ISO Image: leave this empty. Choose **Skip Unattended Installation** if that checkbox is shown.
6. Type: **Linux**. Version: **Linux (64-bit)**, or **Other Linux (64-bit)** if the first name is not in the list.
7. Click **Next**. Set Memory to **4096 MB** and Processors to **2**. Click **Next**.
8. Select **Use an Existing Virtual Hard Disk File**. Click the folder icon, **Add**, and choose `AI-Native-OS.vdi`. Select that disk and click **Choose**, then **Finish**.
9. Select the machine and open **Settings**.
10. **System → Motherboard**. Enable **Enable EFI (special OSes only)**. Leave the chipset as ICH9 if it is already selected. Pointing device can stay as the default.
11. **System → Processor**. Confirm 2 CPUs.
12. **Display → Screen**. Graphics Controller: **VMSVGA**. Video Memory: 16 MB or more.
13. **Storage**. The disk must be attached to a **SATA** controller (AHCI), not IDE. If VirtualBox put it on an IDE controller, click the disk, then the controller menu, and move it to the SATA controller. Add a SATA controller first if the list has none.
14. **Network → Adapter 1**. Enable the adapter. Attached to: **NAT**. Adapter Type: **Intel PRO/1000 MT Desktop (82540EM)**. That is the e1000 device.
15. Click **OK**, then **Start**.

## Log in

The image is a development image. You are root, and there is no password.
The console you see is the virtual screen. A serial console is also
available from the same shell.

If the screen stays at the GRUB menu, press Enter.

## First commands

```text
aios status
aios model status
aios ask "What is AI Native OS?"
aios audit list
aios audit verify
aios gui --once /tmp/aios.ppm
poweroff -f
```

`aios ask` uses the model stored on the disk. The first answer can take
a few minutes on two CPUs. `aios status` should show the audit service
running. `aios gui --once` writes one frame and prints the brand line
`Built by Axe's Era Enterprises`. The same shell is also drawn on the
framebuffer when `/dev/fb0` exists.

To shut down, run `poweroff -f`, or use VirtualBox **Machine → ACPI Shutdown**.

## Known limits of this image

The login is a root shell with no password. Do not put this image on a
network you do not control.

Email, web, and social connectors are in the image, and they stay
"not configured" until you add endpoint files yourself. Do not put
tokens into the audit log. `model.cloud` is an audit stub and does not
open a network connection.

`aios status` prints version `0.4.0-phase4`. `/etc/os-release` on this
disk says `0.7.0-phase7`. The shell version string was left unchanged
because the tree check still requires the older text.

The speech-to-text weights are not in this disk, so `aios voice status`
reports `stt=missing`. Speech out uses espeak. `aios ask` uses the
on-device GGUF and does not need the speech weights.

The framebuffer was boot-tested on QEMU's standard VGA, where
`/dev/fb0` appears and `aios-gui` draws the brand line. The kernel also
includes the VirtualBox VMSVGA driver. QEMU's VMware VGA device is not
a complete VMSVGA, so that driver was not proven on QEMU. If the
VirtualBox window stays on the text console, the shell is still the
login, and `aios gui --once /tmp/aios.ppm` still writes a frame.
