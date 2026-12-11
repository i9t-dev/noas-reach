# Colima CiviCRM-on-WordPress Sandbox Script — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One idempotent bash script that boots a dedicated Colima VM profile (`civicrm-release-sandbox`), provisions a full CiviCRM-on-WordPress stack inside it, exposes the services to the host over the network, and verifies the resulting CiviCRM instance actually works.

**Architecture:** The host-side script (`scripts/colima-civicrm-sandbox.sh`) owns the Colima profile lifecycle (create/start/scp/ssh) and delegates all in-VM provisioning to a second script (`scripts/colima-civicrm-sandbox-provision.sh`) copied in over `colima scp` and run via `colima ssh`. Inside the VM: Apache 2.4 + PHP 8.3 FPM + MariaDB serving WordPress at `/var/www/html/wordpress`; CiviCRM installed as the official WordPress plugin distribution (`civicrm-<ver>-wordpress.tar.gz` from download.civicrm.org) and installed via `cv core:install` (cli-tools), mirroring `scripts/ddev-civicrm-setup.sh`. Host access uses the Colima VM address (`colima ip -p <profile>`, default `192.168.5.15`, directly routable from macOS) with Apache and MariaDB bound to `0.0.0.0` — no DNS or /etc/hosts edits needed. Final verification runs `curl`/`mysql` checks from the **host** against the VM address, so "host can access the instance" is proven, not assumed.

**Tech Stack:** bash, Colima v0.10.3 (vz on arm64, qemu on x86_64), Ubuntu guest VM, Apache 2.4, PHP 8.3 + required extensions, MariaDB, WordPress (latest stable via wp-cli), wp-cli, composer + `civicrm/cli-tools`, CiviCRM 6.21.1 WordPress distribution, curl/mysql-client for verification.

**Spec:** User requirements (2026-12-10): (1) script creates a guest VM in Colima profile `civicrm-release-sandbox`; (2) profile keeps Colima defaults with a small resource footprint; (3) installs all prerequisites for a CiviCRM instance running on WordPress; (4) host can access the new CiviCRM instance and other services through the network; (5) script checks the new CiviCRM instance works once created.

**Verified facts this plan relies on:**
- Repo convention (`scripts/ddev-civicrm-setup.sh`): `CIVICRM_VERSION=6.21.1`, admin `admin`/`admin`, install via `cv core:install --cms-base-url=... --db=mysql://... -m extras.adminUser/Pass/Email`, PHP 8.3, MariaDB.
- Official CiviCRM installation requirements (docs.civicrm.org/installation, cached locally at `~/.agents/cache/civicrm-docs/installation/docs/requirements/index.md`): CiviCRM 6.16+ supports PHP 8.2+ (8.3–8.5 recommended), MariaDB 10.2+ (11.4+ recommended), WordPress 6.3+. Required PHP extensions: bcmath, curl, dom/xml, mbstring, zip, intl, fileinfo, pdo_mysql. PHP ini minimums: `memory_limit=256M`, `max_execution_time=240`, `max_input_time=120`, `post_max_size`/`upload_max_filesize=50M`. MySQL/MariaDB: innodb, triggers, `thread_stack>=192k`, remove `ONLY_FULL_GROUP_BY` from `sql_mode`, load timezone data (`mysql_tzinfo_to_sql`), grant SELECT/INSERT/UPDATE/DELETE/CREATE/DROP/INDEX/ALTER/CREATE TEMPORARY TABLES/LOCK TABLES/TRIGGER/CREATE ROUTINE/ALTER ROUTINE/REFERENCES/CREATE VIEW/SHOW VIEW.
- Official CiviCRM-on-WordPress install (installation/docs/wordpress/index.md): download `civicrm-x.x.x-wordpress` distribution from download.civicrm.org, extract into `wp-content/plugins/`, activate the plugin, run the installer (settings file lands in `wp-content/uploads/civicrm/civicrm.settings.php`).
- Colima defaults: 2 CPUs, 2 GiB memory, 100 GiB disk; VM address routable from the macOS host by default.

## Global Constraints

- Script must be idempotent: re-running on an existing profile must not destroy data or fail.
- Profile name is fixed: `civicrm-release-sandbox`.
- Small footprint: create the profile with Colima defaults (2 CPUs), memory raised to 4 GiB (practical minimum for CiviCRM), disk 60 GiB — all as variables at the top of the script.
- PHP 8.3 + MariaDB (matching the repo's DDEV config), CiviCRM pinned to `6.21.1` (same as `scripts/ddev-civicrm-setup.sh`) in a variable at the top.
- WordPress admin credentials fixed as variables (`admin`/`admin`, matching the existing DDEV script's convention) and printed at the end.
- Host access must work without sudo and without editing `/etc/hosts` (Colima's VM address is directly routable from the macOS host).
- `set -euo pipefail` in both scripts; every step logs a `[step]` line so failures are locatable.
- All apt/wp-cli/cv invocations non-interactive (`DEBIAN_FRONTEND=noninteractive`, `--allow-root`).
- **Every shell command in both scripts must be preceded by a `#` comment explaining the command's purpose, and the comment must not exceed 60 characters.** This applies to all commands in `colima-civicrm-sandbox.sh` and `colima-civicrm-sandbox-provision.sh` (including multi-line blocks — comment each command, not just each block).

## Review Focus

- Re-running the script against an existing profile must be safe (guarded by `colima list` / `colima status` checks and an in-VM provision marker file).
- Provisioning must not depend on interactive prompts.
- Every CiviCRM-required PHP extension and ini directive from the official requirements must actually be installed and set — a missing extension is the most common install failure.
- MariaDB `sql_mode` must not contain `ONLY_FULL_GROUP_BY` or `ANSI`, and timezone tables must be loaded — otherwise CiviCRM scheduled jobs break later.
- Verification must test from the host (curl/mysql to VM IP), not only inside the VM — requirements (4) and (5) are separate and both must be checked.
- MariaDB must bind `0.0.0.0` so the DB ("other services") is reachable from the host on `<VM_ADDR>:3306`.

---

### Task 1: Host-side skeleton — `scripts/colima-civicrm-sandbox.sh`

**Files:**
- Create: `scripts/colima-civicrm-sandbox.sh`

**Interfaces:**
- Produces: functions `ensure_colima()`, `ensure_profile()`; constants `PROFILE="civicrm-release-sandbox"`, `VM_ADDR` (resolved via `colima ip -p "$PROFILE"`), `CIVICRM_VERSION`, `VM_CPUS/VM_MEMORY/VM_DISK`, `WP_ADMIN_USER/PASS/EMAIL`.

- [ ] **Step 1:** Write the script skeleton: shebang, `set -euo pipefail`, config variables block, `log()` helper, `require_cmd()` dependency check (colima, curl).
- [ ] **Step 2:** Implement `ensure_colima()`: verify `colima version` runs; if missing, print install hint (`brew install colima`) and exit 1.
- [ ] **Step 3:** Implement `ensure_profile()`: if `colima list` lacks the profile, run `colima start --profile "$PROFILE" --cpu "$VM_CPUS" --memory "$VM_MEMORY" --disk "$VM_DISK" --arch "$(uname -m)" --vm-type vz` on arm64 else `--vm-type qemu`; if the profile exists but is stopped, `colima start --profile "$PROFILE"`.
- [ ] **Step 4:** Run `bash -n scripts/colima-civicrm-sandbox.sh` to syntax-check; run `shellcheck` if available; verify every command has a purpose comment ≤60 chars.
- [ ] **Step 5:** Commit: `git add scripts/colima-civicrm-sandbox.sh && git commit -m "feat: add colima sandbox host script skeleton"`.

### Task 2: In-VM provisioning script — `scripts/colima-civicrm-sandbox-provision.sh`

**Files:**
- Create: `scripts/colima-civicrm-sandbox-provision.sh`

**Interfaces:**
- Consumes: env vars passed over ssh: `CIVICRM_VERSION`, `WP_ADMIN_USER`, `WP_ADMIN_PASS`, `WP_ADMIN_EMAIL`.
- Produces: running Apache + MariaDB, WordPress installed at `/var/www/html/wordpress`, CiviCRM plugin installed and configured, DB `wordpress` with user `wp`/`wp`, marker file `/tmp/.civicrm-sandbox-provisioned`.

- [ ] **Step 1:** Write the provisioning script skeleton with `set -euo pipefail`, `export DEBIAN_FRONTEND=noninteractive`, and a `log()` helper.
- [ ] **Step 2:** System setup: `apt-get update`, install `apache2`, `mariadb-server`, `mariadb-client`, `php8.3` + `php8.3-{cli,fpm,mysql,gd,curl,mbstring,xml,zip,intl,bcmath,soap,fileinfo}`, `unzip`, `curl`, `composer`, and wp-cli (official phar to `/usr/local/bin/wp`).
- [ ] **Step 3:** Configure PHP ini (FPM + CLI): `memory_limit=512M`, `max_execution_time=300`, `max_input_time=120`, `post_max_size=64M`, `upload_max_filesize=64M`; enable and start `apache2`, `mariadb`, `php8.3-fpm`.
- [ ] **Step 4:** Apache vhost for `/var/www/html/wordpress` on `0.0.0.0:80` with `AllowOverride All` (required for WP permalinks); disable default site; reload apache.
- [ ] **Step 5:** MariaDB non-interactive setup: set `bind-address=0.0.0.0`, remove `ONLY_FULL_GROUP_BY`/`ANSI` from `sql_mode`, set `thread_stack=256K`, load timezone data (`mysql_tzinfo_to_sql /usr/share/zoneinfo | mysql -u root mysql`), create database `wordpress` and user `wp`@`localhost` and `wp`@`%` identified by `wp` with the full CiviCRM grant list (SELECT, INSERT, UPDATE, DELETE, CREATE, DROP, INDEX, ALTER, CREATE TEMPORARY TABLES, LOCK TABLES, TRIGGER, CREATE ROUTINE, ALTER ROUTINE, REFERENCES, CREATE VIEW, SHOW VIEW on `wordpress.*`), restart mariadb.
- [ ] **Step 6:** WordPress via wp-cli: `wp core download --path=/var/www/html/wordpress --allow-root`, `wp config create` (db `wordpress`, user `wp`/`wp`), `wp core install --url="http://$(hostname -I | awk '{print $1}')/wordpress" --title=... --admin_user/--admin_password/--admin_email`.
- [ ] **Step 7:** CiviCRM: download `https://download.civicrm.org/civicrm-${CIVICRM_VERSION}-wordpress.tar.gz` to `/tmp`, extract into `/var/www/html/wordpress/wp-content/plugins/`, install `civicrm/cli-tools` via composer, `wp plugin activate civicrm --allow-root`, then `cv core:install --cms-base-url="http://<vm-ip>/wordpress" --db=mysql://wp:wp@localhost/wordpress -m loadGenerated=1 -m extras.adminUser=$WP_ADMIN_USER -m extras.adminPass=$WP_ADMIN_PASS -m extras.adminEmail=$WP_ADMIN_EMAIL` (same pattern as `scripts/ddev-civicrm-setup.sh`); verify `wp-content/uploads/civicrm/civicrm.settings.php` exists.
- [ ] **Step 8:** `touch /tmp/.civicrm-sandbox-provisioned`; `bash -n` syntax check; verify every command has a purpose comment ≤60 chars; commit.

### Task 3: Wire provisioning into the host script

**Files:**
- Modify: `scripts/colima-civicrm-sandbox.sh`

**Interfaces:**
- Consumes: `scripts/colima-civicrm-sandbox-provision.sh` (same directory).
- Produces: end-to-end flow create → provision → verify.

- [ ] **Step 1:** Add `provision_vm()`: resolve `VM_ADDR="$(colima ip -p "$PROFILE")"`, copy the provision script with `colima scp -p "$PROFILE" scripts/colima-civicrm-sandbox-provision.sh default:/tmp/`, run it with `colima ssh -p "$PROFILE" -- env CIVICRM_VERSION=... WP_ADMIN_USER=... bash /tmp/colima-civicrm-sandbox-provision.sh`.
- [ ] **Step 2:** Make provisioning conditional: skip if `colima ssh -p "$PROFILE" -- test -f /tmp/.civicrm-sandbox-provisioned` succeeds, unless `--force` flag passed.
- [ ] **Step 3:** Add `main()` running `ensure_colima` → `ensure_profile` → `provision_vm` → `verify` in order.
- [ ] **Step 4:** `bash -n` syntax check; commit.

### Task 4: Host-side verification (requirements 4 and 5)

**Files:**
- Modify: `scripts/colima-civicrm-sandbox.sh`

**Interfaces:**
- Consumes: `VM_ADDR` from Task 3.
- Produces: exit code 0 only if all checks pass; prints the CiviCRM URL and credentials.

- [ ] **Step 1:** `curl -fsS "http://${VM_ADDR}/wordpress/"` from the host returns 200 and contains `<title>` (WordPress reachable from host — requirement 4).
- [ ] **Step 2:** `curl -fsS -o /dev/null -w '%{http_code}' "http://${VM_ADDR}/wordpress/wp-admin/"` returns 200 or 302 (WP backend reachable).
- [ ] **Step 3:** In-VM functional check via `colima ssh`: `wp eval 'civicrm_initialize(); echo CRM_Core_Config::singleton()->userFramework;' --path=/var/www/html/wordpress --allow-root` returns `WordPress`, and `wp option get siteurl` matches the VM URL — proves CiviCRM is installed and initialized (requirement 5).
- [ ] **Step 4:** DB-from-host check: `mysql -h "$VM_ADDR" -P 3306 -uwp -pwp wordpress -e 'SELECT 1'` succeeds (other services reachable — requirement 4).
- [ ] **Step 5:** On success print summary: CiviCRM URL `http://<VM_ADDR>/wordpress/wp-admin/admin.php?page=CiviCRM`, admin credentials, DB connection info. `bash -n` check; commit.

### Task 5: Docs and final end-to-end run

**Files:**
- Modify: `README.md`

- [ ] **Step 1:** Add a short README section documenting `./scripts/colima-civicrm-sandbox.sh`, the profile name, URL/credentials, and stop/delete (`colima stop -p civicrm-release-sandbox` / `colima delete -p civicrm-release-sandbox`).
- [ ] **Step 2:** Full end-to-end run: execute the script, confirm all verification checks pass and `curl http://<VM_ADDR>/wordpress/` works from the host.
- [ ] **Step 3:** Re-run the script to confirm idempotency (no re-provision, verification still passes).
- [ ] **Step 4:** Commit README change.
