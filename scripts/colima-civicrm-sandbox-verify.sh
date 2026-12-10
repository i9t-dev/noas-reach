#!/usr/bin/env bash
# Verify the sandbox from the host: WP, wp-admin, CiviCRM, MariaDB.
# Usage: colima-civicrm-sandbox-verify.sh [VM_ADDR]
# Falls back to `colima ip` for the default profile if no address given.

set -euo pipefail

# -- Configuration --
PROFILE="civicrm-release-sandbox"   # fixed Colima profile name
WP_ADMIN_USER="admin"                # WP admin username for the sandbox
WP_ADMIN_PASS="admin"                # WP admin password (dev only!)

log() {
  # Prefix every log line for greppable output
  echo "[verify] $*"
}

main() {
  # Resolve VM address from arg or colima
  local VM_ADDR="${1:-}"
  if [ -z "$VM_ADDR" ]; then
    # Get VM IP from colima when not passed explicitly
    VM_ADDR="$(colima ip -p "$PROFILE")"
  fi
  log "verifying against ${VM_ADDR}"
  # WordPress homepage reachable from the host
  log "check: curl http://${VM_ADDR}/wordpress/ from host"
  curl -fsS "http://${VM_ADDR}/wordpress/" | grep -q "<title>"
  # WP admin reachable from the host (200 or redirect)
  log "check: wp-admin reachable from host"
  local code
  code="$(curl -sS -o /dev/null -w '%{http_code}' "http://${VM_ADDR}/wordpress/wp-admin/")"
  case "$code" in 200|302) ;; *) log "ERROR: wp-admin returned HTTP ${code}"; return 1;; esac
  # CiviCRM initialized inside the VM
  log "check: CiviCRM initializes in VM"
  local fw
  fw="$(colima ssh -p "$PROFILE" -- wp eval 'civicrm_initialize(); echo CRM_Core_Config::singleton()->userFramework;' --path=/var/www/html/wordpress --allow-root)"
  [ "$fw" = "WordPress" ] || { log "ERROR: CiviCRM userFramework='${fw}'"; return 1; }
  # MariaDB reachable from the host on 3306
  log "check: MariaDB reachable from host on ${VM_ADDR}:3306"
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

main "$@"
