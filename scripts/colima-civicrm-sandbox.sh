#!/usr/bin/env bash
# Host driver: create profile, provision VM, verify.

set -euo pipefail

# -- Configuration --
PROFILE="civicrm-release-sandbox"   # fixed Colima profile name
CIVICRM_VERSION="6.21.1"             # matches scripts/ddev-civicrm-setup.sh
WP_ADMIN_USER="admin"                # WP admin username for the sandbox
WP_ADMIN_PASS="admin"                # WP admin password (dev only!)
WP_ADMIN_EMAIL="root@localhost"      # WP admin email
VM_ADDR=""                           # resolved later via colima ip
FORCE=0                              # set to 1 by --force flag

# Find sibling scripts next to this script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROVISION_SCRIPT="${SCRIPT_DIR}/colima-civicrm-sandbox-provision.sh"
ENSURE_PROFILE_SCRIPT="${SCRIPT_DIR}/colima-civicrm-sandbox-ensure-profile.sh"
VERIFY_SCRIPT="${SCRIPT_DIR}/colima-civicrm-sandbox-verify.sh"

# -- Helpers --
log() {
  # Prefix every log line for greppable output
  echo "[colima-sandbox] $*"
}

require_cmd() {
  # Fail early if a required host tool is missing
  if ! command -v "$1" >/dev/null 2>&1; then
    log "ERROR: required command '$1' not found"
    return 1
  fi
}

# -- Steps --
ensure_colima() {
  # Verify colima is installed, else hint at install
  if ! command -v colima >/dev/null 2>&1; then
    log "ERROR: colima not found. Install with: brew install colima"
    return 1
  fi
  # Show colima version for the log
  colima version
  log "colima OK"
}

ensure_profile() {
  # Call the standalone ensure-profile script, capture its VM address
  VM_ADDR="$("$ENSURE_PROFILE_SCRIPT")"
  log "VM address: ${VM_ADDR}"
}

provision_vm() {
  # Skip provisioning if already done, unless --force
  if [ "$FORCE" -eq 0 ] && colima ssh -p "$PROFILE" -- test -f /tmp/.civicrm-sandbox-provisioned 2>/dev/null; then
    log "VM already provisioned (use --force to re-provision)"
    return 0
  fi
  log "copying provision script into VM"
  # Copy provisioner into the guest over colima scp
  colima scp -p "$PROFILE" "$PROVISION_SCRIPT" "default:/tmp/colima-civicrm-sandbox-provision.sh"
  log "running provisioning inside VM (this takes a while)"
  # Run provisioner with config passed as env vars
  colima ssh -p "$PROFILE" -- env \
    CIVICRM_VERSION="$CIVICRM_VERSION" \
    WP_ADMIN_USER="$WP_ADMIN_USER" \
    WP_ADMIN_PASS="$WP_ADMIN_PASS" \
    WP_ADMIN_EMAIL="$WP_ADMIN_EMAIL" \
    bash /tmp/colima-civicrm-sandbox-provision.sh
  log "provisioning complete"
}

verify() {
  # Call the standalone verify script with the VM address
  "$VERIFY_SCRIPT" "$VM_ADDR"
}

main() {
  # Parse flags then run the full pipeline
  while [ $# -gt 0 ]; do
    case "$1" in
      --force) FORCE=1; shift ;;
      *) log "ERROR: unknown argument '$1'"; return 1 ;;
    esac
  done
  # Dependency check for host tools
  require_cmd colima
  require_cmd curl
  ensure_colima
  # Call standalone ensure-profile script, capture VM address
  VM_ADDR="$("$ENSURE_PROFILE_SCRIPT")"
  log "VM address: ${VM_ADDR}"
  provision_vm
  # Call standalone verify script with the VM address
  "$VERIFY_SCRIPT" "$VM_ADDR"
}

main "$@"
