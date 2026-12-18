#!/bin/bash

set -e

if [ ! -d moodle ]; then
  echo "Moodle is missing from the image. Rebuild the image, and do not mount a volume at /var/www/html/moodle." >&2
  exit 1
fi

# Copy volume mounted config
if [ -f config.php ]; then
  cp config.php moodle/config.php

  # Set permissions
  chown www-data:www-data moodle/config.php
fi

# Copy volume mounted local plugins
if [ -d local ]; then
  mkdir -p moodle/public/local
  cp -a local/. moodle/public/local/

  # Set permissions
  chown -R www-data:www-data moodle/public/local
fi

# Copy volume mounted add-on plugins, laid out as in moodle/public
# (for example addons/mod/attendance or addons/course/format/tiles)
if [ -d addons ]; then
  chown -R www-data:www-data addons
  mkdir -p moodle/public
  cp -a addons/. moodle/public/
fi

# Ensure permissions for moodledata
chown -R www-data:www-data moodledata

# Run a pending Moodle upgrade before Apache starts.
# Turn it off with MOODLE_AUTO_UPGRADE=false.
moodle_cli() {
  su www-data -s /bin/sh -c "cd /var/www/html/moodle && php admin/cli/$*"
}

if [ "${MOODLE_AUTO_UPGRADE:-true}" = "true" ]; then
  # This file exists while maintenance mode was turned on by this script.
  # It lets a later start turn maintenance mode off after a failed upgrade is fixed.
  marker="${MOODLE_DATA_ROOT:-moodledata}/.auto-upgrade-maintenance"

  rc=0
  moodle_cli "upgrade.php --is-pending" >/dev/null 2>&1 || rc=$?

  if [ "$rc" -eq 2 ]; then
    echo "Moodle upgrade is pending. Turning on maintenance mode and upgrading."

    # Do not take over maintenance mode that someone else turned on.
    was_on=$(moodle_cli "cfg.php --name=maintenance_enabled" 2>/dev/null || true)
    if [ -f "$marker" ] || [ -z "$was_on" ] || [ "$was_on" = "0" ]; then
      touch "$marker"
    fi
    moodle_cli "maintenance.php --enable" || true

    urc=0
    moodle_cli "upgrade.php --non-interactive" || urc=$?

    if [ "$urc" -eq 0 ]; then
      moodle_cli "purge_caches.php" || true
      if [ -f "$marker" ]; then
        moodle_cli "maintenance.php --disable" || true
        rm -f "$marker"
      fi
      echo "Moodle upgrade finished."
    else
      echo "Moodle upgrade FAILED (exit code $urc). The site stays in maintenance mode. Read the log above, fix the cause, then redeploy." >&2
    fi
  elif [ "$rc" -eq 0 ]; then
    if [ -f "$marker" ]; then
      echo "No upgrade is pending. Turning off the maintenance mode left by an earlier failed upgrade."
      moodle_cli "maintenance.php --disable" || true
      rm -f "$marker"
    fi
  else
    echo "Skipping the upgrade check (exit code $rc). The database may not be ready or Moodle is not installed yet."
  fi
fi

exec "$@"
