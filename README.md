# Moodle Dockerized

A simple, ready-to-use Docker environment for Moodle using Apache, PHP, and MySQL. This setup includes an automated entrypoint that handles Moodle installation, configuration through environment variables, and permission management.

## Features

- **PHP 8.4 & Apache**: Built on official PHP images with all required extensions for Moodle.
- **MySQL 8.4**: Pre-configured database service with health checks.
- **Moodle in the image**: Moodle is downloaded when the image is built, so every container starts the same code and starts fast.
- **Automatic upgrades**: A pending Moodle upgrade runs when the container starts, with maintenance mode on.
- **Add-on plugins**: A volume that survives redeploys (see [Add-on plugins](#add-on-plugins)).
- **Runs on Dokploy**: See [DEPLOYMENT.md](DEPLOYMENT.md) for setup, cron, email, backups, upgrades and troubleshooting.

## Prerequisites

- [Docker](https://www.docker.com/get-started)
- [Docker Compose](https://docs.docker.com/compose/install/)

## Quick Start

1. **Clone the repository:**

```bash
git clone <repository-url>
cd docker-moodle
```

2. **Setup environment variables:**
   Copy the example environment file and adjust values if necessary:

```bash
cp .env.example .env
```

3. **Start the containers:**

```bash
docker compose -f docker-compose-mysql.yml up -d
```

4. **Access Moodle:**
   Open [https://localhost:8080](https://localhost:8080) in your browser.
   _Note: The default configuration enforces HTTPS and maps internal port 80 to 8080._

## Configuration

The following environment variables in your `.env` file control the setup:

### MySQL

> [!NOTE]
> Only needed when running with Docker Compose.

| Variable              | Description                    | Example                    |
| --------------------- | ------------------------------ | -------------------------- |
| `MYSQL_ROOT_PASSWORD` | Root password for MySQL        | `your_mysql_root_password` |
| `MYSQL_DATABASE`      | Name of the database to create | `moodle`                   |
| `MYSQL_USER`          | Database user for Moodle       | `moodle_user`              |
| `MYSQL_PASSWORD`      | Password for the database user | `your_mysql_user_password` |

### Moodle

| Variable              | Description                                                        | Example                    |
| --------------------- | ------------------------------------------------------------------ | -------------------------- |
| `MOODLE_WWW_ROOT`     | The public URL of your Moodle site                                 | `http://example.com`       |
| `MOODLE_DATA_ROOT`    | Path to moodledata inside container                                | `/var/www/html/moodledata` |
| `MOODLE_AUTO_UPGRADE` | Run a pending upgrade when the container starts. Default is `true` | `false`                    |

### Build settings

These are Docker build arguments. They are used when the image is built, not when the container runs.

| Argument         | Description                                                                         | Default     |
| ---------------- | ----------------------------------------------------------------------------------- | ----------- |
| `MOODLE_VERSION` | Moodle branch to download. The newest release of it is used                         | `stable501` |
| `MOODLE_URL`     | Direct download link. Use it to pin a release, such as `.../stable501/moodle-5.1.10.zip` | _(none)_    |
| `MOODLE_BUILD`   | Change it to any new value to download Moodle again                                 | _(none)_    |

> [!NOTE]
> Docker reuses the download step from its cache. Without a new `MOODLE_BUILD` value, a rebuild keeps the Moodle version it already has.

### Database

| Variable              | Description                                    | Example              |
| --------------------- | ---------------------------------------------- | -------------------- |
| `MOODLE_DB_TYPE`      | Database driver (mysqli, pgsql, etc.)          | `mysqli`             |
| `MOODLE_DB_HOST`      | Database host (use `mysql` for Docker Compose) | `localhost`          |
| `MOODLE_DB_NAME`      | Database name                                  | `moodle`             |
| `MOODLE_DB_USER`      | Database username                              | `mysql`              |
| `MOODLE_DB_PASS`      | Database password                              | `password`           |
| `MOODLE_DB_PREFIX`    | Database table prefix                          | `mdl_`               |
| `MOODLE_DB_COLLATION` | Database collation                             | `utf8mb4_0900_ai_ci` |

### Sessions

Optional. Sessions use Redis when `MOODLE_REDIS_HOST` is set.

For a full setup with Valkey on Dokploy, including the server file, passwords and checks, see [DEPLOYMENT.md](DEPLOYMENT.md#sessions-and-caches-with-valkey).

To keep Moodle's caches in Redis too, add a cache store in Moodle:

1. Open **Site administration**, **Plugins**, **Caching**, **Configuration**.
2. Under **Installed cache stores**, add a **Redis** instance. Set the server (`host:port`), the password and a key prefix such as `mdl_`.
3. Under **Stores used when no mapping is present**, set **Application** to the new store. Leave **Session** and **Request** as they are.

Caches are not set by an environment variable. Moodle saves the choice in `moodledata/muc/config.php`, so it is kept with the `moodledata` volume and backup. Purging caches only removes cache keys, so sessions stay.

| Variable                  | Description                          | Default  |
| ------------------------- | ------------------------------------ | -------- |
| `MOODLE_REDIS_HOST`       | Redis host. Empty disables           | _(none)_ |
| `MOODLE_REDIS_PORT`       | Port                                 | `6379`   |
| `MOODLE_REDIS_PASS`       | Password                             | _(none)_ |
| `MOODLE_REDIS_SESSION_DB` | Database number for sessions         | `0`      |
| `MOODLE_REDIS_PREFIX`     | Key prefix for sessions              | `sess_`  |

> [!WARNING]
> With Redis sessions on, nobody can log in while Redis is down. Switching on also logs everyone out once.

## Useful Commands

| Action           | Command                                                       |
| ---------------- | ------------------------------------------------------------- |
| Start services   | `docker compose -f docker-compose-mysql.yml up -d`            |
| Stop services    | `docker compose -f docker-compose-mysql.yml stop`             |
| View logs        | `docker compose -f docker-compose-mysql.yml logs -f`          |
| Rebuild image    | `docker compose -f docker-compose-mysql.yml build --no-cache` |
| Reset everything | `docker compose -f docker-compose-mysql.yml down -v`          |

## Persistence

With Docker Compose, you can mount folders from your computer in `docker-compose-mysql.yml`:

- **Moodle data**: `/var/www/html/moodledata`
- **Local plugins**: `./src/local` → `/var/www/html/local`
- **Add-on plugins**: `./src/addons` → `/var/www/html/addons`
- **Database**: `/var/lib/mysql`

## How the container starts

Each time the container starts, `entrypoint.sh` does this:

1. It copies a mounted `config.php` over `moodle/config.php`.
2. It copies the `local/` volume into `moodle/public/local/`.
3. It copies the `addons/` volume into `moodle/public/`.
4. It fixes the owner of `moodledata`.
5. If a Moodle upgrade is pending, it turns on maintenance mode, runs the upgrade, clears the caches and turns maintenance mode off. Set `MOODLE_AUTO_UPGRADE=false` to skip this step.

Moodle itself is downloaded when the image is built (see [Build settings](#build-settings)). It is not a volume, so plugins installed from the admin page are not kept (see below).

If the upgrade fails, the site stays in maintenance mode and the reason is in the container log. Fix the cause and redeploy: when nothing is pending any more, the container turns maintenance mode off by itself. The database is not rolled back, so keep a backup (see [Upgrades](DEPLOYMENT.md#upgrades)).

> [!WARNING]
> Do not mount a volume inside `/var/www/html/moodle`. It would hide the Moodle that is in the image. Use the `local/` and `addons/` volumes instead.

## Add-on plugins

Plugins you install from the admin page are saved inside the container. They are lost when the container is recreated (every deploy, for example). Moodle then says the plugins are missing, but their data stays in the database.

To keep them, put the plugin code in a volume mounted at `/var/www/html/addons`. Use the same folders as `moodle/public`:

```
addons/
  mod/attendance/            activity modules
  mod/customcert/
  blocks/configurable_reports/
  course/format/tiles/       course formats
  auth/edwiserbridge/        authentication plugins
  report/payments/
  grade/export/checklist/
  local/gradebook/           local plugins
```

**To add a plugin:**

1. Download the zip from the Moodle plugins directory.
2. Unzip it into the right folder in the `addons` volume. For example, `mod_zoom` goes to `mod/zoom`, `block_attendance` to `blocks/attendance`, and `format_tiles` to `course/format/tiles`.
3. Make `www-data` (user ID 33) the owner of the files.
4. Redeploy. The container runs the plugin upgrade when it starts.

The plugin version must match the version in the database, or Moodle will ask for an upgrade.

To see which plugins are missing:

```bash
php admin/cli/uninstall_plugins.php --show-missing
```

> [!CAUTION]
> Never click "Uninstall" on a missing plugin. It deletes the plugin's data, such as issued certificates.
