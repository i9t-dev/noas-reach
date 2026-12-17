#!/usr/bin/env bash
# Verify sandbox via colima ssh: WP, wp-admin, CiviCRM, DB.
# Usage: colima-civicrm-sandbox-verify.sh [VM_ADDR]

set -euo pipefail

# -- Configuration --
PROFILE="civicrm-release-sandbox"   # fixed Colima profile name
WP_ADMIN_USER="admin"                # WP admin username for the sandbox
WP_ADMIN_PASS="admin"                # WP admin password (dev only!)

log() {
  # Prefix every log line for greppable output
  echo "[verify] $*"
}

# Run a command inside the VM
in_vm() {
  # Checks run in guest; host cannot route to VM IP on qemu
  ssh -F "${HOME}/.colima/_lima/colima-${PROFILE}/ssh.config" "lima-colima-${PROFILE}" $1
}

main() {
  # Resolve VM address from arg or ensure-profile helper
  local VM_ADDR="${1:-}"
  if [ -z "$VM_ADDR" ]; then
    # Get VM IP by running the ensure-profile script
    VM_ADDR="$(bash "$(dirname "${BASH_SOURCE[0]}")/colima-civicrm-sandbox-ensure-profile.sh" 2>/dev/null)" || VM_ADDR="192.168.5.3"
  fi
  log "verifying sandbox (profile ${PROFILE})"
  # WordPress homepage serves a page with a <title>
  log "check: WordPress homepage"
  local home_html
  home_html="$(mktemp)"
  if curl -fsS -m 3 "http://${VM_ADDR}:8080/" -o "$home_html" 2>/dev/null; then
    grep -q "<title>" "$home_html" || { log "ERROR: WP homepage has no title"; return 1; }
  else
    # slirp IP not host-routable: check from inside the VM
    in_vm 'curl -fsS http://127.0.0.1:8080/ -o /tmp/h.html && grep -q "<title>" /tmp/h.html' || { log "ERROR: WP homepage check failed"; return 1; }
  fi
  # In-VM loopback on the SITE_URL port (Site Health REST/loopback checks need it)
  log "check: in-VM loopback on localhost:8080"
  in_vm 'curl -fsS -m 3 http://localhost:8080/ -o /tmp/lb.html && grep -q "<title>" /tmp/lb.html' || { log "ERROR: in-VM loopback on localhost:8080 failed"; return 1; }
  # WP admin reachable (200 or redirect)
  log "check: wp-admin reachable"
  local code
  code="$(curl -s -m 3 -o /dev/null -w "%{http_code}" "http://${VM_ADDR}:8080/wp-admin/" 2>/dev/null || echo 000)"
  if [ "$code" != "200" ] && [ "$code" != "302" ]; then
    code="$(in_vm 'curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:8080/wp-admin/' 2>/dev/null || echo 000)"
  fi
  case "$code" in 200|302) ;; *) log "ERROR: wp-admin returned HTTP ${code}"; return 1;; esac
  # Guest internet egress over HTTP and HTTPS
  log "check: guest internet egress (HTTP+HTTPS)"
  in_vm 'curl -fsSI -m 10 http://example.com/ -o /dev/null && curl -fsSI -m 10 https://download.civicrm.org/ -o /dev/null' || { log "ERROR: guest egress check failed"; return 1; }
  # CiviCRM initializes and reports WordPress as the CMS
  log "check: CiviCRM initializes in VM"
  local ver
  ver="$(in_vm "sudo wp eval 'civicrm_initialize(); echo CRM_Utils_System::version();' --path=/var/www/html/wordpress --allow-root")"
  case "$ver" in 6.*) ;; *) log "ERROR: CiviCRM version check got '${ver}'"; return 1;; esac
  # MariaDB reachable and civicrm tables exist
  log "check: MariaDB with civicrm_* tables"
  in_vm 'sudo mysql -h 127.0.0.1 -uwp -pwp wordpress -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=\"wordpress\" AND table_name LIKE \"civicrm_%\""' | grep -qE '[1-9]' || { log "ERROR: no civicrm_* tables found"; return 1; }
  log "all verification checks passed (CiviCRM ${ver})"
  echo
  echo "=================================================="
  echo " CiviCRM sandbox is up"
  echo " WordPress:   http://localhost:8080/  (via colima-civicrm-sandbox-tunnel.sh)"
  echo " CiviCRM:     http://localhost:8080/wp-admin/admin.php?page=CiviCRM"
  echo " WP admin:    ${WP_ADMIN_USER} / ${WP_ADMIN_PASS}"
  echo " Stop:        colima stop -p ${PROFILE}"
  echo " Delete:      colima delete -p ${PROFILE}"
  echo "=================================================="
}

main "$@"
