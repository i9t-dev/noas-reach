# Sandbox Network Access Requirements Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `scripts/colima-civicrm-sandbox-ensure-profile.sh` (and the sandbox it produces) satisfy the three requirements in its header comment: host→guest DB/web access, guest→internet HTTP/HTTPS, and host↔guest SSH tunnels.

**Architecture:** vzNAT already gives the host a routable VM IP for web (Apache :80). MariaDB must listen on the vzNAT address (or 0.0.0.0) so the host can reach :3306. Guest internet egress already works via NAT but needs an explicit verification check. SSH tunnels are provided by a small helper that wraps `ssh -F <lima ssh.config> -N -L` so they survive and are documented.

**Tech Stack:** Bash, Colima v0.10.3 / lima (vz + vzNAT), MariaDB, Apache, ssh.

**Spec:** Header comment at `scripts/colima-civicrm-sandbox-ensure-profile.sh:6-10`.

## Global Constraints

- Every shell command in the scripts must have a `#` purpose comment ≤60 chars (user requirement, verified via awk).
- Profile name fixed: `civicrm-release-sandbox`; `set -euo pipefail`; idempotent scripts.
- Keep the vz + `--network-address` (vzNAT) setup — it is what makes host→guest IP access possible on x86_64 macOS.

## Review Focus

- MariaDB reachable from host on the vzNAT IP, not just 127.0.0.1 inside the VM.
- Guest can still reach the internet after any network change (HTTPS downloads during provisioning).
- Tunnel helper must not break when the VM is restarted (IP may change → helper resolves IP fresh each run).
- VM address resolution must keep working for both qemu (serial.log) and vz (ssh query) fallbacks.

## Task 1: Guarantee MariaDB listens on the host-reachable address

**Files:**
- Modify: `scripts/colima-civicrm-sandbox-provision.sh` (bind-address + grant for host subnet)
- Modify: `scripts/colima-civicrm-sandbox-verify.sh` (add host-side TCP/DB check)

**Interfaces:**
- Consumes: `VM_ADDR` printed by ensure-profile (already the vzNAT IP).
- Produces: verify script gains a `mariadb reachable from host` check.

- [ ] **Step 1:** In provisioner, after MariaDB install, run `sudo mysql -e "SET GLOBAL ..."`-style config so `bind-address = 0.0.0.0` in `/etc/mysql/mariadb.conf.d/50-server.cnf` and restart; grant `wp`@`%` (or the vzNAT subnet `192.168.64.%`) with password `wp`.
- [ ] **Step 2:** In verify script add check: `mysql -h "$VM_ADDR" -P 3306 -uwp -pwp -e 'SELECT 1' wordpress` from the host succeeds.
- [ ] **Step 3:** Run `./scripts/colima-civicrm-sandbox.sh --force` end-to-end; confirm verify passes including the new DB check.
- [ ] **Step 4:** Commit.

## Task 2: Pin guest internet egress (HTTP + HTTPS) in verify

**Files:**
- Modify: `scripts/colima-civicrm-sandbox-verify.sh`

- [ ] **Step 1:** Add in-VM checks: `curl -fsSI https://download.civicrm.org/` and `curl -fsSI http://example.com/` return 2xx/3xx.
- [ ] **Step 2:** Run verify; confirm both checks pass.
- [ ] **Step 3:** Commit.

## Task 3: SSH tunnel helper

**Files:**
- Create: `scripts/colima-civicrm-sandbox-tunnel.sh`
- Modify: `README.md` (document the three access modes)

- [ ] **Step 1:** Script resolves VM IP (reuse ensure-profile output), then runs `ssh -F ~/.colima/_lima/colima-${PROFILE}/ssh.config -N -L "${LOCAL_PORT:-8080}:127.0.0.1:${REMOTE_PORT:-80}" lima-colima-${PROFILE}`; usage comment at top; every command has a ≤60-char `#` comment.
- [ ] **Step 2:** Test: start tunnel in background, `curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/`, expect 200, then kill tunnel.
- [ ] **Step 3:** Update README "Direct browser access" section: web via VM IP directly, DB via `mysql -h <VM_ADDR> -uwp -pwp`, tunnels via the helper script.
- [ ] **Step 4:** Commit.

## Task 4: Update header comment of ensure-profile to reference implemented behavior

**Files:**
- Modify: `scripts/colima-civicrm-sandbox-ensure-profile.sh:6-10`

- [ ] **Step 1:** Replace the requirement comment with a short "What this provides" comment pointing at verify checks and the tunnel script.
- [ ] **Step 2:** Re-run awk comment-length check on all four scripts + new script.
- [ ] **Step 3:** Commit; push branch; PR #10 picks up the commits.
