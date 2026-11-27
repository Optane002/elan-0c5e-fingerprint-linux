# ELAN 04f3:0c5e fingerprint reader on Linux (HP ProBook 440 G8)

The ELAN `04f3:0c5e` Match-on-Chip fingerprint reader, found in the **HP ProBook 440 G8** and other HP laptops, works on Windows but not with the libfprint that Linux distributions ship. `fprintd-list` reports **"No devices available"** because upstream libfprint lists the reader as *unsupported*.

A community driver called **`elanmoc2`** (by Davide Depau) supports this reader. It is under review upstream as [libfprint MR !330](https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/330) but hasn't been merged yet. This guide builds that driver from source and installs it **without replacing any distribution files**.

> ⚠️ **Experimental, community-maintained driver.** It works well for me, but you use it at your own risk. Your password login is never removed, and everything here can be undone with `./uninstall.sh`.

## Tested on

| | |
|---|---|
| Laptop | HP ProBook 440 G8 (BIOS T70 01.24.03) |
| Reader | `04f3:0c5e` ELAN Microelectronics Corp. ELAN:ARM-M4 |
| OS | Debian 13 (trixie), kernel 6.12, GNOME 48 on Wayland |
| fprintd | 1.94.5 (Debian package) |
| Driver | `elanmoc2` branch, commit `11f0316` (libfprint 1.94.9 base) |
| Works | Detecting the reader, enrolling several fingers, verifying (match and no-match), GNOME lock screen, `sudo` |

Other Debian/Ubuntu-based distributions should work the same way, but they are untested. If you try one, please open an issue saying whether it worked.

## Check that you have this reader

```bash
lsusb | grep -i 04f3:0c5e
```
If nothing is printed, this guide isn't for your reader. Look up your ID on the [libfprint supported devices list](https://fprint.freedesktop.org/supported-devices.html).

## Is it safe?

- **No kernel changes.** libfprint is an ordinary program library: no kernel modules, no DKMS, nothing that loads at boot.
- **No firmware flashing.** The driver only sends normal sensor commands.
- **Distro files are untouched.** Everything goes into `/usr/local`, which the system checks before `/usr/lib`. Package upgrades won't overwrite it, and removing it brings back the stock library.
- **You can't be locked out.** Fingerprint is added as an *alternative* to your password, never a replacement.

## Install

```bash
git clone <this-repo-url> elan-0c5e-fingerprint-guide
cd elan-0c5e-fingerprint-guide
less install.sh          # please read scripts before running them
./install.sh --lockscreen-fix
```

The script:
1. checks that the `04f3:0c5e` reader is present
2. installs build dependencies plus `fprintd` and `libpam-fprintd` via apt (asks for your password)
3. clones the `elanmoc2` branch into `~/src/libfprint-elanmoc2`, **pinned to the tested commit**
4. builds it as your normal user and installs it into `/usr/local`
5. checks that the system loads the new library
6. with `--lockscreen-fix`, applies the lock screen fix described below

If it worked, `fprintd-list $USER` shows **"ELAN Match-on-Chip 2"**.

<details>
<summary>Manual steps (what the script does)</summary>

```bash
sudo apt install -y git meson ninja-build gcc pkg-config libglib2.0-dev libgusb-dev \
  libpixman-1-dev libssl-dev libgudev-1.0-dev libudev-dev libcairo2-dev fprintd libpam-fprintd

git clone -b elanmoc2 https://gitlab.freedesktop.org/Depau/libfprint.git ~/src/libfprint-elanmoc2
cd ~/src/libfprint-elanmoc2
git checkout 11f0316d069cc90c154c8cb0e46478388c5e2a74

meson setup builddir --prefix=/usr/local --libdir=lib/$(gcc -print-multiarch) \
  -Dintrospection=false -Ddoc=false -Dgtk-examples=false -Dinstalled-tests=false \
  -Dudev_rules=disabled -Dudev_hwdb=disabled
ninja -C builddir
sudo ninja -C builddir install
sudo ldconfig
sudo systemctl restart fprintd
fprintd-list $USER
```
</details>

## Enroll and enable

```bash
fprintd-enroll                         # right index finger; touch and lift repeatedly
fprintd-enroll -f left-index-finger    # optional extra finger
fprintd-verify -f any                  # should say verify-match
```

> `fprintd-verify` without `-f any` checks only the **first** enrolled finger, so touching a different registered finger gives `verify-no-match`. That is expected.

Turn on fingerprint for login and `sudo`. Keep a second terminal open with `sudo -s` while you test, just in case:

```bash
sudo pam-auth-update      # tick "Fingerprint authentication" with Space, then Tab → OK
```

You can also manage fingerprints in **GNOME Settings → System → Users → Fingerprint Login**.

## GNOME lock screen shows "timeout" ← read this

By default, the GNOME lock screen stops waiting for a fingerprint after **30 seconds** and shows a timeout message. It looks broken, but it isn't: press **Esc** to get the password field back. This is standard `pam_fprintd` behaviour and happens with every fingerprint reader.

To make the lock screen wait indefinitely (`./install.sh --lockscreen-fix` does this for you):

```bash
sudo cp /etc/pam.d/gdm-fingerprint /etc/pam.d/gdm-fingerprint.bak
sudo sed -i -E 's/^(auth[[:space:]]+required[[:space:]]+pam_fprintd\.so)[[:space:]]*$/\1 timeout=-1/' /etc/pam.d/gdm-fingerprint
grep pam_fprintd /etc/pam.d/gdm-fingerprint   # should show: auth required pam_fprintd.so timeout=-1
```

Password entry keeps working the whole time.

## Good to know

- **Dual-booting Windows?** Fingerprints are stored on the sensor chip, and Windows tends to **wipe prints it didn't create**. Expect to re-enroll on Linux after booting Windows, and vice versa.
- **First login after boot** may ask for your password rather than your finger. That's intentional: the password unlocks your GNOME keyring. After that, the lock screen and `sudo` accept your finger.
- `sudo` waits about 10 seconds for a finger, then asks for your password.
- Enroll messages like `enroll-finger-not-centered` just mean one touch was off-centre. Keep going.

## Uninstall

```bash
./uninstall.sh
```
This deletes your enrolled prints, removes the `/usr/local` build, restores the lock screen file from its backup, and switches back to the distribution's libfprint. Afterwards, run `sudo pam-auth-update` to untick fingerprint authentication.

## Help get this merged upstream

The real fix is for `elanmoc2` to be merged into libfprint, so every distribution supports this reader out of the box. If it works for you, leave a short, polite test report (laptop model, reader ID, distro, what worked) on [MR !330](https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/330). Please don't post "+1"s or "when will this be merged?" comments.

## Credits

- Driver: Davide Depau and contributors, [`elanmoc2` branch](https://gitlab.freedesktop.org/Depau/libfprint/-/tree/elanmoc2)
- [libfprint](https://gitlab.freedesktop.org/libfprint/libfprint) / [fprintd](https://gitlab.freedesktop.org/libfprint/fprintd) projects (LGPL-2.1+)

This repository contains only documentation and helper scripts. It doesn't redistribute any libfprint code or binaries.
