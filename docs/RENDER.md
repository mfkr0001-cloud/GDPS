# Neixorino GDPS on Render

This repository includes a Render Blueprint for a two-service deployment:

- `neixorino-gdps`: PHP 8.3, Caddy and MuchoCore.
- `neixorino-db`: private MariaDB 11.4 with a persistent disk.

The database is MariaDB rather than Render PostgreSQL because MuchoCore uses MySQL-compatible PDO connections, InnoDB migrations and MySQL advisory locks.

## Deploy

1. Open the Render Dashboard and choose **New → Blueprint**.
2. Connect the GitHub repository `mfkr0001-cloud/GDPS`.
3. Select the branch containing this `render.yaml`.
4. Review the two services and confirm deployment.
5. Wait for both services to start.
6. Open the public URL of `neixorino-gdps` and check `/health`. It must return plain text `1`.
7. Open `/admin/`. The initial administrator username is `admin`; the password is the generated `MUCHO_ADMIN_PASSWORD` environment variable in the web service.

## Persistent data

Both services use persistent disks. Do not remove or recreate the MariaDB disk unless you intend to erase GDPS accounts, levels and saves. The app disk stores the Cloud Save key, admin bootstrap, moderation/control state, backups and uploaded files.

## Important

- Keep the database service private. Do not add a public database port.
- Keep `DB_PASS`, `MARIADB_ROOT_PASSWORD` and `MUCHO_ADMIN_PASSWORD` private.
- The web container runs Caddy and PHP-FPM in one Render web service because the original multi-container Docker Compose stack cannot be started as a Render web service directly. The original Compose deployment remains available for VPS use.
- This Blueprint uses paid Starter services and persistent disks. Render's free instances do not provide the persistent storage required for a production GDPS.
- Render terminates public HTTPS at its edge. Caddy listens on the assigned `PORT` inside the container.
- Geometry Dash client compatibility still requires real-device testing after deployment.
