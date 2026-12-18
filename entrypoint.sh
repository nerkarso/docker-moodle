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
  rc=0
  moodle_cli "upgrade.php --is-pending" >/dev/null 2>&1 || rc=$?

  if [ "$rc" -eq 2 ]; then
    echo "Moodle upgrade is pending. Turning on maintenance mode and upgrading."

    # Only turn maintenance mode off again if it was off before.
    was_on=$(moodle_cli "cfg.php --name=maintenance_enabled" 2>/dev/null || true)
    moodle_cli "maintenance.php --enable" || true

    urc=0
    moodle_cli "upgrade.php --non-interactive" || urc=$?

    if [ "$urc" -eq 0 ]; then
      moodle_cli "purge_caches.php" || true
      if [ "$was_on" != "1" ]; then
        moodle_cli "maintenance.php --disable" || true
      fi
      echo "Moodle upgrade finished."
    else
      echo "Moodle upgrade FAILED (exit code $urc). The site stays in maintenance mode. Read the log above, fix the cause, then redeploy." >&2
    fi
  elif [ "$rc" -ne 0 ]; then
    echo "Skipping the upgrade check (exit code $rc). The database may not be ready or Moodle is not installed yet."
  fi
fi

exec "$@"
