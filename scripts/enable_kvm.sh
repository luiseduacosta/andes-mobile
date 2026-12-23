#!/usr/bin/env bash
set -euo pipefail

# One-time KVM enable helper. Must be run with sudo.
if [ "${EUID:-$(id -u)}" -ne 0 ]; then
  echo "ERROR: run this script with sudo: sudo \"$0\"" >&2
  exit 1
fi

BLACKLIST="/etc/modprobe.d/blacklist-kvm.conf"
if [ -f "$BLACKLIST" ]; then
  mv "$BLACKLIST" "${BLACKLIST}.disabled"
  echo "Disabled KVM blacklist: ${BLACKLIST}.disabled"
fi

if grep -qw vmx /proc/cpuinfo; then
  MODULE="kvm_intel"
elif grep -qw svm /proc/cpuinfo; then
  MODULE="kvm_amd"
else
  echo "ERROR: CPU does not expose vmx/svm virtualization." >&2
  exit 1
fi

modprobe "$MODULE"
echo "Loaded module: $MODULE"
ls -l /dev/kvm
echo "KVM is ready. Run: ./scripts/run_android.sh"
