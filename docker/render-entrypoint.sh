#!/usr/bin/env bash
set -Eeuo pipefail

APP_ROOT=/var/www/mucho-core
DATA_ROOT=/var/lib/muchocore

: "${DB_HOST:?DB_HOST is required}"
: "${DB_NAME:?DB_NAME is required}"
: "${DB_USER:?DB_USER is required}"
: "${DB_PASS:?DB_PASS is required}"
: "${MUCHO_ADMIN_PASSWORD:?MUCHO_ADMIN_PASSWORD is required}"

mkdir -p "$DATA_ROOT/storage" "$DATA_ROOT/storage/control" \
    "$DATA_ROOT/storage/backups/admin-v2" "$DATA_ROOT/storage/music-public" \
    "$DATA_ROOT/storage/release-uploads" "$DATA_ROOT/releases/android"
chown -R www-data:www-data "$DATA_ROOT"
chmod 750 "$DATA_ROOT" "$DATA_ROOT/storage"

# Keep writable server data on Render's persistent disk.
if [ -d "$APP_ROOT/storage" ] && [ ! -L "$APP_ROOT/storage" ]; then
    cp -an "$APP_ROOT/storage/." "$DATA_ROOT/storage/" 2>/dev/null || true
    rm -rf "$APP_ROOT/storage"
fi
ln -sfn "$DATA_ROOT/storage" "$APP_ROOT/storage"

mkdir -p "$APP_ROOT/releases"
if [ -d "$APP_ROOT/releases/android" ] && [ ! -L "$APP_ROOT/releases/android" ]; then
    cp -an "$APP_ROOT/releases/android/." "$DATA_ROOT/releases/android/" 2>/dev/null || true
    rm -rf "$APP_ROOT/releases/android"
fi
ln -sfn "$DATA_ROOT/releases/android" "$APP_ROOT/releases/android"

mkdir -p "$APP_ROOT/config"
if [ ! -s "$DATA_ROOT/cloudsave.key" ]; then
    openssl rand -base64 32 > "$DATA_ROOT/cloudsave.key"
fi
chmod 640 "$DATA_ROOT/cloudsave.key"
ln -sfn "$DATA_ROOT/cloudsave.key" "$APP_ROOT/config/cloudsave.key"

cat > "$DATA_ROOT/runtime.env" <<EOF
DB_HOST=$DB_HOST
DB_PORT=${DB_PORT:-3306}
DB_NAME=$DB_NAME
DB_USER=$DB_USER
DB_PASS=$DB_PASS
MUCHO_ADMIN_BOOTSTRAP=$DATA_ROOT/admin-bootstrap.php
MUCHO_CONTROL_DIR=$DATA_ROOT/storage/control
MUCHO_BACKUP_DIR=$DATA_ROOT/storage/backups/admin-v2
MUCHO_PROTECT_AUDIT_DIR=$DATA_ROOT/storage/protect-audit
MUCHO_PROTECT_PENALTY_DIR=$DATA_ROOT/storage/protect-penalties
MUCHO_GD_VERSIONS=${MUCHO_GD_VERSIONS:-all}
EOF
chmod 640 "$DATA_ROOT/runtime.env"
mkdir -p "$DATA_ROOT/storage/protect-audit" "$DATA_ROOT/storage/protect-penalties"
chown -R www-data:www-data "$DATA_ROOT/storage"

php -r '
$cfg = [
  "username" => getenv("ADMIN_USER") ?: "admin",
  "password_hash" => password_hash((string)getenv("MUCHO_ADMIN_PASSWORD"), PASSWORD_DEFAULT),
];
$file = "<?php\nreturn " . var_export($cfg, true) . ";\n";
if (file_put_contents("/var/lib/muchocore/admin-bootstrap.php", $file, LOCK_EX) === false) {
  fwrite(STDERR, "Cannot write persistent admin bootstrap file.\n");
  exit(1);
}
'
chmod 640 "$DATA_ROOT/admin-bootstrap.php"
chown root:www-data "$DATA_ROOT/admin-bootstrap.php"

# Wait for the private MariaDB service before applying schema migrations.
ready=0
for attempt in $(seq 1 60); do
    if php -r '
      try {
        new PDO(
          "mysql:host=" . getenv("DB_HOST") . ";port=" . (getenv("DB_PORT") ?: "3306") . ";dbname=" . getenv("DB_NAME"),
          getenv("DB_USER"),
          getenv("DB_PASS"),
          [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
        );
        exit(0);
      } catch (Throwable $e) { exit(1); }
    '; then
        ready=1
        break
    fi
    echo "Waiting for Neixorino MariaDB ($attempt/60)..."
    sleep 2
done
if [ "$ready" -ne 1 ]; then
    echo "MariaDB did not become ready within 120 seconds." >&2
    exit 1
fi

php bin/migrate.php migrate
exec /usr/bin/supervisord -c /etc/supervisor/supervisord.conf
