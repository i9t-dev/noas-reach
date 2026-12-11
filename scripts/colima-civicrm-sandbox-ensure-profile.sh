#!/usr/bin/env bash
# Create/start the Colima profile, print its VM address.

set -euo pipefail

# -- Configuration --
PROFILE="civicrm-release-sandbox"   # fixed Colima profile name
VM_CPUS="2"                          # keep Colima default CPU count
VM_MEMORY="4"                        # GiB; practical minimum for CiviCRM
VM_DISK="60"                         # GiB disk for the VM

log() {
  # Log to stderr so stdout stays clean for the VM address
  echo "[ensure-profile] $*" >&2
}

main() {
  # Verify colima is installed before doing anything
  if ! command -v colima >/dev/null 2>&1; then
    log "ERROR: colima not found. Install with: brew install colima"
    return 1
  fi
  # Create the profile if absent, start it if stopped
  if colima list | grep -q "^${PROFILE}"; then
    log "profile '${PROFILE}' exists"
    if ! colima status -p "$PROFILE" 2>/dev/null | grep -q Running; then
      # Start existing stopped profile with defaults
      colima start --profile "$PROFILE"
    fi
  else
    log "creating profile '${PROFILE}'"
    local vm_type="qemu"
    if [ "$(uname -m)" = "arm64" ]; then
      vm_type="vz"
    fi
    # Create VM with vzNAT so the VM IP is reachable from the host
    colima start --profile "$PROFILE" \
      --cpu "$VM_CPUS" --memory "$VM_MEMORY" --disk "$VM_DISK" \
      --arch "$(uname -m)" --vm-type "$vm_type" --network-address
  fi
  # Print the VM IP so the caller can capture it
  if colima ip -p "$PROFILE" 2>/dev/null; then
    return 0
  fi
  # Fallback 1: ask the VM for its vzNAT address (col0/lo interface) via ssh
  colima ssh -p "$PROFILE" -- ip -4 -o addr show 2>/dev/null \
    | awk '$2 ~ /^(col|lima)/ {print $4}' | cut -d/ -f1 | head -1 && return 0
  # Fallback 2: read the VM IPv4 from the lima serial log (qemu only)
  grep -oE '192\.168\.[0-9]+\.[0-9]+' \
    "${HOME}/.colima/_lima/colima-${PROFILE}/serial.log" | sort -u | tail -1
}

main "$@"
