#!/bin/bash
# Lock the Drupal installer (install.php, core/install.php) once the site is installed.
#
# Apache refuses the installer when the flag file exists (drupal-installer-lock.conf). This script
# creates the flag file when Drupal reports that its installer has finished. If the site is not
# installed yet (a new site, an install in progress, or a volume that is still being copied), a
# background check runs every QUANT_DRUPAL_INSTALLER_CHECK_INTERVAL seconds (default 30) and locks
# the installer after setup.
#
# Opt out (for example, to reinstall a site): set QUANT_DRUPAL_INSTALLER=open and redeploy.
#
# The platform wrapper runs this script under "set -e", so it must never exit non-zero.

FLAG=/usr/local/share/quant/drupal-installed
TAG="[drupal-installer-lock]"
DRUPAL_ROOT=/opt/drupal
INTERVAL="${QUANT_DRUPAL_INSTALLER_CHECK_INTERVAL:-30}"

# Drupal sets the state value install_task to "done" only when the installer finishes. A drush
# bootstrap alone can succeed part way through a browser install, and a lock then would break it.
#
# Read the value straight from the key_value table. Do not use "drush state:get" or any other
# command that boots the Drupal kernel: the installer keeps its caches in memory and never clears
# the cache tables, so a full boot during an install saves a half-installed core.extension and
# state to the database cache. The finished site then has no themes (500 errors, the "core"
# fallback theme) and this check never sees "done". sql:query loads settings.php only.
# The table prefix comes from the same variables as settings.php. (drush --db-prefix quotes the
# table name in a form MySQL refuses.)
is_installed() {
    [ -x "$DRUPAL_ROOT/vendor/bin/drush" ] || return 1
    local table="${DB_PREFIX:-${MARIADB_PREFIX:-}}key_value"
    (cd "$DRUPAL_ROOT" && vendor/bin/drush sql:query \
        "SELECT value FROM ${table} WHERE collection = 'state' AND name = 'install_task'" 2>/dev/null) \
        | grep -qx 's:4:"done";'
}

lock() {
    mkdir -p "$(dirname "$FLAG")" && touch "$FLAG" && echo "$TAG Drupal is installed: install.php is locked (403)"
}

wait_then_lock() {
    until is_installed; do
        sleep "$INTERVAL"
    done
    lock
}

main() {
    rm -f "$FLAG"
    if [ "${QUANT_DRUPAL_INSTALLER:-}" = "open" ]; then
        echo "$TAG QUANT_DRUPAL_INSTALLER=open: the installer stays reachable. Remove the variable after setup."
        return 0
    fi
    if is_installed; then
        lock
        return 0
    fi
    echo "$TAG Drupal is not installed yet: install.php locks after setup (checked every ${INTERVAL}s)"
    wait_then_lock &
    disown
}

main || echo "$TAG WARNING: installer lock skipped"
exit 0
