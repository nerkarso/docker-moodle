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

The [build settings](README.md#build-settings) go in the **Build-time Arguments** box on the **Environment** tab, for example `MOODLE_BUILD=2026-12-17`. You do not need them for a first deploy: the defaults download the latest Moodle 5.1.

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

## Sessions and caches with Valkey

[Valkey](https://valkey.io) is a Redis-compatible store. Moodle can keep its sessions and its application cache in it, instead of on disk. This section shows how to run Valkey on Dokploy and connect Moodle to it. The image already includes the PHP Redis extension, which works with Valkey.

> [!NOTE]
> Valkey is optional. Without it, Moodle keeps sessions and caches in `moodledata`.

### Steps

1. [Create the Valkey app](#1-create-the-valkey-app) and give it a config file with two passwords.
2. [Connect Moodle](#2-connect-moodle): add the `MOODLE_REDIS_*` variables, then redeploy. Sessions now use Valkey.
3. In Moodle, add a Redis cache store and point the **Application** cache at it.
4. [Check that it works](#3-check-that-it-works).

### What to expect

- **Faster pages after a cache purge or restart.** Caches survive a Moodle restart because they live in Valkey.
- **Moodle needs Valkey to log in.** If Valkey is down, nobody can log in. Keep it running.
- **Everyone is logged out once** when you switch sessions to Valkey.
- **Valkey needs very little memory** for sessions and caches (a few MB for a small site).

### 1. Create the Valkey app

In the same Dokploy project as Moodle, create an **Application** from a Docker image:

| Setting       | Value                                  |
| ------------- | -------------------------------------- |
| Image         | `valkey/valkey:9.2.2-alpine`           |
| Command       | leave empty                            |
| Args          | `valkey-server`, then `/etc/valkey/valkey.conf` (one per line) |
| Volume mount  | `/data` (keeps the data across restarts) |
| File mount    | `valkey.conf` at `/etc/valkey/valkey.conf` |
| Memory limit  | 6 GB (`6442450944` bytes), see below   |

Do not add a domain or a published port. Valkey is only for other apps in the same project, which reach it by its Dokploy app name on port `6379`.

> [!WARNING]
> Leave **Command** empty. It replaces the image's start script. Use **Args** only.

Pin the image version. Do not use `latest`.

#### The `valkey.conf` file

```
bind 0.0.0.0
port 6379
protected-mode yes
dir /data
appendonly yes
appendfsync everysec
maxmemory 4gb
maxmemory-policy noeviction
user default on >CHANGE_ME_MOODLE_PASSWORD ~* &* +@all -@admin
user admin on >CHANGE_ME_ADMIN_PASSWORD ~* &* +@all
```

Replace both passwords with long random ones (for example `openssl rand -base64 30`).

- **`user default`** is the login Moodle uses. Moodle's Redis settings only take a password, so Moodle can only log in as `default`. It cannot run admin commands such as `CONFIG`.
- **`user admin`** can run everything. Use it only for Valkey Admin or `valkey-cli`.
- **`appendonly yes`** writes changes to disk, so sessions survive a restart. With `everysec`, a crash can lose about the last second.
- **`maxmemory 4gb`** with **`noeviction`** means that when memory is full, writes fail instead of data being deleted. That is safer for sessions, but a full Valkey stops logins. Watch its memory use.
- Set the container **memory limit** about 1.5 times `maxmemory`. The background save of the data file can briefly need extra memory.

#### Server setting

Valkey warns if memory overcommit is off. On the Docker host, run once:

```bash
echo "vm.overcommit_memory = 1" > /etc/sysctl.d/20-valkey.conf
sysctl --system
```

This setting is for the whole server. Restart Valkey afterwards.

### 2. Connect Moodle

#### Sessions

Add these to the Moodle app's **Environment** tab:

```
MOODLE_REDIS_HOST=<valkey app name>
MOODLE_REDIS_PORT=6379
MOODLE_REDIS_PASS=<the password of the default user>
MOODLE_REDIS_SESSION_DB=0
MOODLE_REDIS_PREFIX=sess_
```

If the Moodle app uses a `config.php` file mount, it must contain the Redis block from `config-dist.php`. The mount replaces the file in the image, so a new block in the repository does nothing until you paste it in. Then redeploy Moodle.

#### Application cache

1. In Moodle, open **Site administration**, **Plugins**, **Caching**, **Configuration**.
2. Add a **Redis** instance. Set the server to `<valkey app name>:6379`, the same password, and the prefix `mdl_`.
3. Under **Stores used when no mapping is present**, set **Application** to the new store. Leave **Session** and **Request** alone.

Moodle saves this in `moodledata/muc/config.php`. Purging caches only removes cache keys, so sessions are not lost.

### 3. Check that it works

From the Docker host, run `valkey-cli` inside the Valkey container:

```bash
# should say: NOAUTH Authentication required
docker exec <container> valkey-cli ping

# should say: PONG
docker exec <container> valkey-cli --user default --pass '<password>' --no-auth-warning ping

# should be refused with NOPERM
docker exec <container> valkey-cli --user default --pass '<password>' --no-auth-warning config get maxmemory
```

After a login, Valkey should hold keys that start with `sess_`. After you open a few pages, it should also hold keys that start with `mdl_`:

```bash
docker exec <container> valkey-cli --user admin --pass '<admin password>' --no-auth-warning --scan --pattern 'sess_*'
```

Also check that no port is published to the internet. From another machine, port `6379` should be closed.

### 4. Valkey Admin (optional)

[Valkey Admin](https://valkey.io/topics/valkey-admin/) is a web page for browsing keys and running commands.

> [!WARNING]
> Valkey Admin has no login of its own. Anyone who can open the page can run commands as the user you connect with. Never put it on a public domain without protection.

Create another **Application** from the image `valkey/valkey-admin` (pin a version, for example `1.4.0`) with:

- Environment: `DEPLOYMENT_MODE=Web`
- A published port: `8080` to `8080`. Keep that port closed in your firewall.

Do not put the Valkey password in its environment. You enter it in the page.

Open it through an SSH tunnel:

```bash
ssh -N -L 8080:127.0.0.1:8080 <your-server>
```

Use `127.0.0.1` and not `localhost` in the tunnel. On many servers `localhost` means IPv6 first, and Docker only listens on IPv4, so the tunnel would not connect.

Then browse to `http://localhost:8080` on your computer. Connect with host `<valkey app name>`, port `6379`, user `admin`, and no TLS.

### Valkey troubleshooting

| Problem                                      | Cause and fix                                                                 |
| -------------------------------------------- | ----------------------------------------------------------------------------- |
| Nobody can log in                            | Valkey is down, full or the password is wrong. Check the Valkey app and logs. |
| `NOAUTH` or `WRONGPASS` in Moodle logs       | `MOODLE_REDIS_PASS` does not match the `default` user's password.             |
| `NOPERM` for the `default` user              | Moodle used a command that `-@admin` blocks. Look at the command in the log.  |
| Valkey keeps restarting                      | **Command** is set, or `valkey.conf` has a mistake. Clear it and check logs.   |
| Warning about memory overcommit              | Set `vm.overcommit_memory = 1` on the host (see above).                       |
| Writes fail with `OOM command not allowed`   | Valkey reached `maxmemory`. Raise the limit or look for what fills it.        |
| Moodle shows an error about the Redis class  | The image was built without the PHP Redis extension. Rebuild it.              |
| You changed `valkey.conf` and nothing changed | Redeploy the Valkey app. The file is read at start.                           |

## Upgrades

Moodle is part of the image, and a pending upgrade runs by itself when the container starts. So an upgrade is a deploy.

### Update to the newest release of the same version (for example 5.1.x)

1. Run the database and `moodledata` backups by hand and check the files reach the bucket.
2. In **Build-time Arguments**, set `MOODLE_BUILD` to a new value, such as today's date.
3. Deploy. Dokploy builds an image with the newest Moodle. When the container starts it turns on maintenance mode, upgrades, clears caches and turns maintenance mode off.
4. Check the container log for `Moodle upgrade finished.`, then log in and open a course.

A deploy that keeps the same `MOODLE_BUILD` keeps the same Moodle, so a settings change never upgrades Moodle by accident.

### Move to a new major version (for example 5.1 to 5.2)

1. Do the backups first. Moodle cannot be downgraded, so the database backup is your only way back.
2. Check that the new version supports the PHP version in the `Dockerfile`, and that every plugin in `addons` has a release for it. Plugins without one block the upgrade.
3. In **Build-time Arguments**, set `MOODLE_VERSION` (for example `stable502`) and a new `MOODLE_BUILD`.
4. Deploy and check the log, as above.

To run the upgrade yourself instead, set `MOODLE_AUTO_UPGRADE=false`. Then run, after the container is up:

```bash
php admin/cli/maintenance.php --enable
php admin/cli/upgrade.php --non-interactive
php admin/cli/purge_caches.php
php admin/cli/maintenance.php --disable
```

Run them as `www-data` from the `moodle` folder, for example:

```bash
docker exec -u www-data -w /var/www/html/moodle <container> php admin/cli/upgrade.php --is-pending
```

(`--is-pending` ends with exit code 2 when an upgrade is needed.)

### Pin a release

Set `MOODLE_URL` to a release link, such as `https://packaging.moodle.org/stable501/moodle-5.1.10.zip`. Do not pin to a release older than the version your database already has. Moodle refuses to start on older code. The weekly builds (`5.1.10+`) are newer than the plain release.

### If the upgrade fails

The site stays in maintenance mode, and the log shows why. Fix the cause (often a plugin without a compatible version) and deploy again. On the next start the container turns maintenance mode off by itself, or runs the upgrade again if it is still pending. If you must go back, restore the database backup and deploy the previous version.

## Moving to a new server

1. Turn on maintenance mode on the old site: `php admin/cli/maintenance.php --enable`.
2. Dump the database with `mysqldump --single-transaction --routines --triggers` and import it on the new server. Compare the row counts.
3. Copy `moodledata`. You can skip `cache`, `localcache`, `sessions`, `temp` and `trashdir`, but save any plugin zips from `temp` first.
4. Copy the plugin code into the `addons` volume. It is not in `moodledata`.
5. Deploy with the new `MOODLE_WWW_ROOT`.
6. Replace the old address in saved content:
   `php public/admin/tool/replace/cli/replace.php --search=//old.example.com --replace=//new.example.com --non-interactive`
7. Run the upgrade. Then run `php admin/cli/uninstall_plugins.php --show-missing` and check that nothing is listed.