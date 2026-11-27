#!/usr/bin/env bash
# Build and install the community "elanmoc2" libfprint driver for the
# ELAN 04f3:0c5e Match-on-Chip fingerprint reader (HP ProBook 440 G8 and others).
#
# - Builds from source (nothing prebuilt is downloaded).
# - Installs ONLY into /usr/local, so the distro's libfprint package is untouched
#   and package upgrades won't overwrite it. Undo with ./uninstall.sh.
#
# Usage: ./install.sh [--lockscreen-fix] [--force]
#   --lockscreen-fix  stop the GNOME lock screen fingerprint prompt timing out after 30 s
#   --force           continue even if the 04f3:0c5e reader isn't detected
set -euo pipefail

REPO_URL="https://gitlab.freedesktop.org/Depau/libfprint.git"
BRANCH="elanmoc2"
COMMIT="11f0316d069cc90c154c8cb0e46478388c5e2a74"   # head of upstream MR !330 when tested
SRC_DIR="${SRC_DIR:-$HOME/src/libfprint-elanmoc2}"
PREFIX="/usr/local"

LOCKSCREEN_FIX=0
FORCE=0
for arg in "$@"; do
  case "$arg" in
    --lockscreen-fix) LOCKSCREEN_FIX=1 ;;
    --force) FORCE=1 ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

say()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mError: %s\033[0m\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Run as your normal user (not root); the script uses sudo when needed."
command -v apt-get >/dev/null || die "This script supports Debian/Ubuntu-based systems (apt) only."

say "Checking for the ELAN 04f3:0c5e reader"
if lsusb 2>/dev/null | grep -qi '04f3:0c5e'; then
  echo "Found: $(lsusb | grep -i '04f3:0c5e')"
elif [ "$FORCE" -eq 1 ]; then
  echo "Reader not found, continuing because of --force."
else
  die "ELAN 04f3:0c5e not found in lsusb. This guide is for that reader only (use --force to override)."
fi

say "Installing build dependencies and fprintd (sudo)"
sudo apt-get update
sudo apt-get install -y git meson ninja-build gcc pkg-config \
  libglib2.0-dev libgusb-dev libpixman-1-dev libssl-dev libgudev-1.0-dev \
  libudev-dev libcairo2-dev fprintd libpam-fprintd

say "Fetching source into $SRC_DIR (pinned to ${COMMIT:0:7})"
if [ ! -d "$SRC_DIR/.git" ]; then
  mkdir -p "$(dirname "$SRC_DIR")"
  git clone -b "$BRANCH" "$REPO_URL" "$SRC_DIR"
fi
git -C "$SRC_DIR" fetch -q origin "$BRANCH" || true
git -C "$SRC_DIR" checkout -q "$COMMIT"
[ "$(git -C "$SRC_DIR" rev-parse HEAD)" = "$COMMIT" ] || die "Could not check out commit $COMMIT"

MULTIARCH="$(gcc -print-multiarch)"
[ -n "$MULTIARCH" ] || die "Could not determine multiarch library directory"

say "Configuring and building (no sudo)"
cd "$SRC_DIR"
rm -rf builddir
meson setup builddir --prefix="$PREFIX" --libdir="lib/$MULTIARCH" \
  -Dintrospection=false -Ddoc=false -Dgtk-examples=false \
  -Dinstalled-tests=false -Dudev_rules=disabled -Dudev_hwdb=disabled
ninja -C builddir

say "Installing into $PREFIX (sudo)"
sudo ninja -C builddir install
sudo ldconfig

LDCONFIG="$(command -v ldconfig || echo /sbin/ldconfig)"   # /sbin isn't in a normal user's PATH on Debian
FIRST_LIB="$("$LDCONFIG" -p | awk '/libfprint-2\.so\.2 /{print $NF; exit}')"
case "$FIRST_LIB" in
  "$PREFIX"/*) echo "System will load: $FIRST_LIB" ;;
  *) die "The system still prefers $FIRST_LIB over the new build. Check /etc/ld.so.conf.d/." ;;
esac

sudo systemctl restart fprintd || true

if [ "$LOCKSCREEN_FIX" -eq 1 ]; then
  say "Applying GNOME lock screen timeout fix (sudo)"
  F=/etc/pam.d/gdm-fingerprint
  if [ ! -f "$F" ]; then
    echo "$F not found (not using GDM?), skipping."
  elif grep -qE '^auth[[:space:]]+required[[:space:]]+pam_fprintd\.so.*timeout=' "$F"; then
    echo "A timeout is already set in $F, leaving it alone."
  else
    sudo cp -n "$F" "$F.bak"
    sudo sed -i -E 's/^(auth[[:space:]]+required[[:space:]]+pam_fprintd\.so)[[:space:]]*$/\1 timeout=-1/' "$F"
    grep -E '^auth.*pam_fprintd' "$F"
  fi
fi

say "Checking the reader"
fprintd-list "$USER" || true

cat <<'EOF'

Done. Next steps:
  1. Enroll a finger:        fprintd-enroll            (or: fprintd-enroll -f left-index-finger)
  2. Test it:                fprintd-verify -f any
  3. Enable fingerprint for login/sudo (keep a `sudo -s` terminal open while testing):
                             sudo pam-auth-update      (tick "Fingerprint authentication")
Undo everything with ./uninstall.sh
EOF
