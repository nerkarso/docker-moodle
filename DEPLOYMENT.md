# Deployment

How to run this image on [Dokploy](https://dokploy.com), and how to look after the site. For the environment variables, see the [README](README.md#configuration).

Create two applications in one project: the database and Moodle.

## MySQL

Use the `mysql:8.4` image. Under **Advanced**, add these **Arguments** (one per line, no space at the start) and leave **Command** empty:

```
--innodb-buffer-pool-size=4G
--innodb-flush-log-at-trx-commit=2
--sync-binlog=0
```

> [!WARNING]
> The last two arguments make saving faster on servers with slow disks. The trade-off: after a power cut or a server crash, you can lose the last second of data.

## Moodle

Create an **Application** from this repository with the **Dockerfile** build type. Add the environment variables from the [README](README.md#configuration). Set `MOODLE_DB_HOST` to the app name of the MySQL service.

Add these mounts under **Advanced**, **Volumes**:

| Type   | Name             | Path in the container                     |
| ------ | ---------------- | ----------------------------------------- |
| File   | `config.php`     | `/var/www/html/config.php`                |
| Volume | `moodledata`     | `/var/www/html/moodledata`                |
| Volume | `moodle-plugins` | `/var/www/html/local`                     |
| Volume | `moodle-addons`  | `/var/www/html/addons`                    |
| File   | `php-moodle.ini` | `/usr/local/etc/php/conf.d/zz-moodle.ini` |

- The `config.php` mount should have the same content as `config-dist.php`. It replaces the file in the image, so **changes to `config-dist.php` do nothing on a server until you paste them into this mount.**
- Keep volume names the same. A new name means an empty volume.
- `php-moodle.ini` sets PHP limits without a rebuild. The PHP defaults (2 MB uploads, 10,000 cached files) are too small for Moodle:

```ini
upload_max_filesize = 100M
post_max_size = 110M
memory_limit = 256M
max_input_vars = 5000
display_errors = Off
opcache.max_accelerated_files = 30000
opcache.memory_consumption = 512
opcache.interned_strings_buffer = 64
opcache.revalidate_freq = 60
```

Add a **domain** with container port `80`, HTTPS on, and Let's Encrypt.

## Cron

Moodle needs a cron job every minute. In the Moodle app, open **Schedules** and add:

| Field    | Value                                                                                    |
| -------- | ---------------------------------------------------------------------------------------- |
| Name     | `Moodle cron`                                                                            |
| Schedule | `* * * * *`                                                                              |
| Shell    | bash                                                                                     |
| Command  | `su www-data -s /bin/sh -c "php /var/www/html/moodle/admin/cli/cron.php --keep-alive=0"` |

- `--keep-alive=0` ends each run when its work is done. Without it, each run waits about three minutes, and Dokploy shows `Superseded` errors.

## Email

In Moodle, open **Site administration**, **Server**, **Email**, **Outgoing mail configuration**. Enter the SMTP host and port (for example `mail.example.com:587`), set security to `TLS`, and add the username and password. Use a no-reply address on the same domain as the SMTP user. Then send the test message.

## Backups

**1. Add a destination.** In Dokploy, open **Settings**, **S3 Destinations**, and add a bucket.

**2. Add the backups.**

| What             | Where in Dokploy               | Schedule     | When          | Keep |
| ---------------- | ------------------------------ | ------------ | ------------- | ---- |
| Moodle database  | MySQL service, **Backups**     | `0 2 * * *`  | daily 02:00   | 7    |
| `moodledata`     | Moodle app, **Volume Backups** | `30 2 * * *` | daily 02:30   | 3    |
| `moodle-plugins` | Moodle app, **Volume Backups** | `45 2 * * 0` | Sunday 02:45  | 3    |
| `moodle-addons`  | Moodle app, **Volume Backups** | `0 3 * * 0`  | Sunday 03:00  | 3    |

- A schedule reads: minute, hour, day of month, month, day of week. `*` means "every".
- **Keep** is how many backups are stored. Three daily backups only go back three days.
- After you add each backup, run it once by hand and check that the file is in the bucket.
- After you add or update a plugin, run its backup by hand. Do not wait for Sunday.

## Upgrades

Run these after the Moodle code changes (a redeploy that downloaded a newer version, or restored plugins). Take a database dump first.

```bash
php admin/cli/upgrade.php --is-pending      # exit code 2 means an upgrade is needed
php admin/cli/upgrade.php --non-interactive
php admin/cli/purge_caches.php
```

Run them as `www-data` from the `moodle` folder, for example:

```bash
docker exec -u www-data -w /var/www/html/moodle <container> php admin/cli/upgrade.php
```

## Moving to a new server

1. Turn on maintenance mode on the old site: `php admin/cli/maintenance.php --enable`.
2. Dump the database with `mysqldump --single-transaction --routines --triggers` and import it on the new server. Compare the row counts.
3. Copy `moodledata`. You can skip `cache`, `localcache`, `sessions`, `temp` and `trashdir`, but save any plugin zips from `temp` first.
4. Copy the plugin code into the `addons` volume. It is not in `moodledata`.
5. Deploy with the new `MOODLE_WWW_ROOT`.
6. Replace the old address in saved content:
   `php public/admin/tool/replace/cli/replace.php --search=//old.example.com --replace=//new.example.com --non-interactive`
7. Run the upgrade. Then run `php admin/cli/uninstall_plugins.php --show-missing` and check that nothing is listed.