#!/usr/bin/env bash
# Host driver: create profile, provision VM, verify.

set -euo pipefail

# -- Configuration --
PROFILE="civicrm-release-sandbox"   # fixed Colima profile name
CIVICRM_VERSION="6.21.1"             # matches scripts/ddev-civicrm-setup.sh
VM_CPUS="2"                          # keep Colima default CPU count
VM_MEMORY="4"                        # GiB; practical minimum for CiviCRM
VM_DISK="60"                         # GiB disk for the VM
WP_ADMIN_USER="admin"                # WP admin username for the sandbox
WP_ADMIN_PASS="admin"                # WP admin password (dev only!)
WP_ADMIN_EMAIL="root@localhost"      # WP admin email
VM_ADDR=""                           # resolved later via colima ip
FORCE=0                              # set to 1 by --force flag

# Resolve script dir so provisioner is found next to this script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROVISION_SCRIPT="${SCRIPT_DIR}/colima-civicrm-sandbox-provision.sh"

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
  # Create the profile if absent, start it if stopped
  if colima list | grep -q "^${PROFILE}"; then
    log "profile '${PROFILE}' exists"
    if ! colima status -p "$PROFILE" 2>/dev/null | grep -q Running; then
      # Start existing stopped profile with defaults
      colima start --profile "$PROFILE"
    fi
  else
    log "creating profile '${PROFILE}' (cpus=${VM_CPUS} mem=${VM_MEMORY}GiB disk=${VM_DISK}GiB)"
    local vm_type="qemu"
    if [ "$(uname -m)" = "arm64" ]; then
      vm_type="vz"
    fi
    # Create new VM with small resource footprint
    colima start --profile "$PROFILE" \
      --cpu "$VM_CPUS" --memory "$VM_MEMORY" --disk "$VM_DISK" \
      --arch "$(uname -m)" --vm-type "$vm_type"
  fi
  # Resolve the VM IP for host-side access
  VM_ADDR="$(colima ip -p "$PROFILE")"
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
  # WordPress homepage reachable from the host
  log "verify: curl http://${VM_ADDR}/wordpress/ from host"
  curl -fsS "http://${VM_ADDR}/wordpress/" | grep -q "<title>"
  # WP admin reachable from the host (200 or redirect)
  log "verify: wp-admin reachable from host"
  local code
  code="$(curl -sS -o /dev/null -w '%{http_code}' "http://${VM_ADDR}/wordpress/wp-admin/")"
  case "$code" in 200|302) ;; *) log "ERROR: wp-admin returned HTTP ${code}"; return 1;; esac
  # CiviCRM initialized inside the VM
  log "verify: CiviCRM initializes in VM"
  local fw
  fw="$(colima ssh -p "$PROFILE" -- wp eval 'civicrm_initialize(); echo CRM_Core_Config::singleton()->userFramework;' --path=/var/www/html/wordpress --allow-root)"
  [ "$fw" = "WordPress" ] || { log "ERROR: CiviCRM userFramework='${fw}'"; return 1; }
  # MariaDB reachable from the host on 3306
  log "verify: MariaDB reachable from host on ${VM_ADDR}:3306"
  colima ssh -p "$PROFILE" -- mysql -h "$VM_ADDR" -P 3306 -uwp -pwp wordpress -e 'SELECT 1' >/dev/null
  log "all verification checks passed"
  echo
  echo "=================================================="
  echo " CiviCRM sandbox is up"
  echo " WordPress:   http://${VM_ADDR}/wordpress/"
  echo " CiviCRM:     http://${VM_ADDR}/wordpress/wp-admin/admin.php?page=CiviCRM"
  echo " WP admin:    ${WP_ADMIN_USER} / ${WP_ADMIN_PASS}"
  echo " MariaDB:     mysql -h ${VM_ADDR} -P 3306 -uwp -pwp wordpress"
  echo " Stop:        colima stop -p ${PROFILE}"
  echo " Delete:      colima delete -p ${PROFILE}"
  echo "=================================================="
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
  ensure_profile
  provision_vm
  verify
}

main "$@"
