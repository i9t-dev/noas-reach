
## Install, use

See <https://i9t-dev.github.io/noas-reach>.

## Hack

Set up the base [CiviCRM](https://civicrm.org/) instance using [DDEV](https://ddev.com/):

```shell-session
% ./scripts/ddev-civicrm-setup.sh

Configuring a 'php' project named 'noas-reach' with docroot '' at '/Users/chrp/Workspaces/noas-reach'.
For full details use 'ddev describe'.
[...]
Found code for civicrm-core in /var/www/html/core
Found code for civicrm-setup in /var/www/html/core/setup
Creating file /var/www/html/private/civicrm.settings.php
Creating civicrm_* database tables in db
```

Set up the `/etc/hosts` file, to ensure the development environment works offline:

```shell-session
% ddev hostname

'ddev hostname ' must be run with administrator privileges

% sudo ddev hostname

Invalid arguments supplied. Please use 'ddev hostname [hostname] [ip]'

% sudo ddev hostname noas-reach.ddev.site 127.0.0.1
```

### Colima sandbox (CiviCRM on WordPress in a VM)

Alternatively, boot a dedicated [Colima](https://github.com/abiosoft/colima) VM
profile that runs a full CiviCRM-on-WordPress stack:

```shell-session
% ./scripts/colima-civicrm-sandbox.sh
```

The script creates the `civicrm-release-sandbox` profile, installs Apache,
PHP 8.3 (via php-fpm proxy), MariaDB and WordPress inside it, installs
CiviCRM 6.21.1, and then verifies (inside the VM, via `colima ssh`) that the
instance works. Once done it prints the URLs and credentials:

- WordPress: `http://<vm-ip>/` (admin `admin` / `admin`)
- CiviCRM: `http://<vm-ip>/wp-admin/admin.php?page=CiviCRM`
- MariaDB: `mysql -h 127.0.0.1 -uwp -pwp wordpress` (inside the VM)

The VM IP is printed by `./scripts/colima-civicrm-sandbox-ensure-profile.sh`
(it is read from the Colima serial log, since this Colima version has no
`colima ip` command). On qemu the host cannot route to that address directly;
to browse from the host, forward a port, e.g.
`colima ssh -p civicrm-release-sandbox -- -N -L 8080:127.0.0.1:80` and open
`http://localhost:8080/`. Re-running the script is safe (provisioning is
skipped unless `--force` is passed). Stop or delete the sandbox with
`colima stop -p civicrm-release-sandbox` /
`colima delete -p civicrm-release-sandbox`.

The steps are also available as standalone scripts:

- `./scripts/colima-civicrm-sandbox-ensure-profile.sh` — create/start the
  profile and print its VM address.
- `./scripts/colima-civicrm-sandbox-verify.sh [VM_ADDR]` — run the health
  checks against a running sandbox.

### Direct browser access (no manual port-forwarding)

A persistent tunnel is running in the background. If it ever stops, restart it:

```bash
ssh -F ~/.colima/_lima/colima-civicrm-release-sandbox/ssh.config \
    -N -L 8080:127.0.0.1:80 lima-colima-civicrm-release-sandbox
```

Then browse:

- WordPress: http://localhost:8080/
- WP admin:  http://localhost:8080/wp-admin/  (admin / admin)
- CiviCRM:   http://localhost:8080/wp-admin/admin.php?page=CiviCRM
