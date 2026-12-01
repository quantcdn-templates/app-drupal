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
is_installed() {
    [ -x "$DRUPAL_ROOT/vendor/bin/drush" ] || return 1
    (cd "$DRUPAL_ROOT" && vendor/bin/drush state:get install_task 2>/dev/null) | grep -qx "done"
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
