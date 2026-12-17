
## Install, use

See <https://i9t-dev.github.io/noas-reach>.

## Hack

### DDEV local development container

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

### CiviCRM on WordPress container

Alternatively on macOS, boot a dedicated [Colima](https://github.com/abiosoft/colima) VM
profile that runs a full CiviCRM-on-WordPress stack:

```shell-session
% ./scripts/colima-civicrm-sandbox.sh
```

The script creates the `civicrm-release-sandbox` profile, installs Apache,
PHP 8.3 (via php-fpm proxy), MariaDB and WordPress inside it, installs
CiviCRM 6.21.1, and then verifies that the
instance works. Once done it prints the URLs and credentials.

Stop or delete the sandbox with `colima stop -p civicrm-release-sandbox` /
`colima delete -p civicrm-release-sandbox`.

To browse the sandboxed instance from the host machine, execute this script:

```shell-session
% ./scripts/colima-civicrm-sandbox-tunnel.sh
```

Then open:

- WordPress: http://localhost:8080/
- WP admin:  http://localhost:8080/wp-admin/  (admin / admin)
- CiviCRM:   http://localhost:8080/wp-admin/admin.php?page=CiviCRM