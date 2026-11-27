#!/usr/bin/env bash
# Remove the /usr/local elanmoc2 libfprint build installed by install.sh and
# return to the distro's own libfprint.
set -euo pipefail

SRC_DIR="${SRC_DIR:-$HOME/src/libfprint-elanmoc2}"
[ "$(id -u)" -ne 0 ] || { echo "Run as your normal user (not root)." >&2; exit 1; }

echo "==> Deleting your enrolled fingerprints (stored on the sensor chip and in fprintd)"
fprintd-delete "$USER" || true

if [ -f "$SRC_DIR/builddir/build.ninja" ]; then
  echo "==> Uninstalling from /usr/local (sudo)"
  sudo ninja -C "$SRC_DIR/builddir" uninstall
else
  echo "==> Build dir not found; removing the installed files directly (sudo)"
  MULTIARCH="$(gcc -print-multiarch 2>/dev/null || echo x86_64-linux-gnu)"
  sudo rm -f /usr/local/lib/"$MULTIARCH"/libfprint-2.so* \
             /usr/local/lib/"$MULTIARCH"/pkgconfig/libfprint-2.pc \
             /usr/local/share/metainfo/org.freedesktop.libfprint.metainfo.xml
  sudo rm -rf /usr/local/include/libfprint-2
fi
sudo ldconfig
sudo systemctl restart fprintd || true

if [ -f /etc/pam.d/gdm-fingerprint.bak ]; then
  echo "==> Restoring /etc/pam.d/gdm-fingerprint from backup (sudo)"
  sudo mv /etc/pam.d/gdm-fingerprint.bak /etc/pam.d/gdm-fingerprint
fi

cat <<'EOF'

Done. The distro's libfprint is in use again (the reader will show "No devices available").
If you enabled fingerprint login, you can turn it off with:  sudo pam-auth-update
To also remove fprintd:  sudo apt purge fprintd libpam-fprintd
The source folder can be deleted:  rm -rf ~/src/libfprint-elanmoc2
EOF
