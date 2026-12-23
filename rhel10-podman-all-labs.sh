#!/usr/bin/env bash
set -euo pipefail
if [ "$(id -u)" -eq 0 ]; then echo 'Run as your regular RHEL user, not root.'; exit 1; fi
command -v podman >/dev/null || sudo dnf install -y podman
for c in acme-wp-backend-ts acme-wp-app-ts acme-wp-frontend-ts; do
  if podman container exists "$c"; then echo "Container already exists: $c"; exit 1; fi
done
for v in acme-wp-backend-ts acme-wp-app-ts; do
  if podman volume exists "$v"; then echo "Volume already exists: $v"; exit 1; fi
done
if podman network exists acme-troubles; then echo 'Network already exists: acme-troubles'; exit 1; fi
if [ -e "$HOME/podman-practice" ]; then
  echo 'Existing ~/podman-practice found. Move it to a backup location before running this setup.'; exit 1
fi
D="$HOME/podman-practice"
mkdir -p "$D"/{q1,q2,q3,q4,q5}
cat > "$D/q1/index.html" <<'EOF'
<h1>Podman Lab - Bind Mount</h1>
EOF
cat > "$D/q2/index.html" <<'EOF'
<h1>Podman Lab - Copy and Reload</h1>
EOF
cat > "$D/q2/default.conf" <<'EOF'
server {
    listen 80;
    server_name localhost;
    root /usr/share/nginx/html;
    index index.html;
}
EOF
cat > "$D/q3/index.html.template" <<'EOF'
<h1>Welcome to ${SITE_NAME}</h1>
EOF
cat > "$D/q3/Containerfile" <<'EOF'
FROM docker.io/library/nginx:stable
ENV SITE_NAME="RHEL Lab"
COPY index.html.template /etc/nginx/templates/index.html.template
EOF
# Nginx templates normally render into conf.d; use a startup script for HTML.
cat > "$D/q3/entrypoint.sh" <<'EOF'
#!/bin/sh
set -eu
printf '<h1>Welcome to %s</h1>\n' "$SITE_NAME" > /usr/share/nginx/html/index.html
exec nginx -g 'daemon off;'
EOF
cat >> "$D/q3/Containerfile" <<'EOF'
COPY entrypoint.sh /usr/local/bin/lab-entrypoint
RUN chmod +x /usr/local/bin/lab-entrypoint
ENTRYPOINT ["/usr/local/bin/lab-entrypoint"]
EOF
cat > "$D/q4/Containerfile" <<'EOF'
FROM docker.io/library/mariadb:11
EOF
cat > "$D/q5/README.txt" <<'EOF'
Three-tier WordPress lab: use wordpress:php8.3-fpm, mariadb:11 and nginx:stable.
See the accompanying instructions for network and volume commands.
EOF
podman pull docker.io/library/nginx:stable
podman pull docker.io/library/mariadb:11
podman pull docker.io/library/wordpress:php8.3-fpm
podman build -t localhost/lab-nginx-env:1 "$D/q3"
podman build -t localhost/lab-mariadb:1 "$D/q4"
echo "Lab files and images ready in $D"

# Q6 troubleshooting stack
D="$HOME/podman-practice/q6"
mkdir -p "$D"
podman pull docker.io/library/mariadb:latest
podman pull docker.io/library/wordpress:php8.2-fpm
podman pull docker.io/library/nginx:latest
cat > "$D/default.conf" <<'CONF'
server {
    listen 80;
    server_name _;
    root /var/www/html;
    index index.php index.html;
    location / { try_files $uri $uri/ /index.php?$args; }
    location ~ \.php$ {
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
        fastcgi_pass acme-wp-app-ts:9000;
    }
}
CONF
podman network create acme-troubles
podman volume create acme-wp-backend-ts
podman volume create acme-wp-app-ts
# Intentional first failure for the exercise; do not initialize the database.
podman run -d --name acme-wp-backend-ts --network acme-troubles docker.io/library/mariadb:latest
sleep 3
echo 'Initial database failure (expected):'
podman ps -a --filter name=acme-wp-backend-ts
podman logs acme-wp-backend-ts || true
podman rm -f acme-wp-backend-ts
podman run -d --name acme-wp-backend-ts --network acme-troubles \
  -v acme-wp-backend-ts:/var/lib/mysql \
  -e MARIADB_ROOT_PASSWORD=acme -e MARIADB_DATABASE=wordpress \
  -e MARIADB_USER=wpuser -e MARIADB_PASSWORD=wppass docker.io/library/mariadb:latest
podman run -d --name acme-wp-app-ts --network acme-troubles \
  -v acme-wp-app-ts:/var/www/html \
  -e WORDPRESS_DEBUG=true -e WORDPRESS_DB_HOST=acme-wp-backend-ts \
  -e WORDPRESS_DB_USER=wpuser -e WORDPRESS_DB_PASSWORD=wppass \
  -e WORDPRESS_DB_NAME=wordpress docker.io/library/wordpress:php8.2-fpm
podman run -d --name acme-wp-frontend-ts --network acme-troubles \
  -p 8094:80 -v acme-wp-app-ts:/var/www/html \
  -v "$D/default.conf:/etc/nginx/conf.d/default.conf:ro,Z" docker.io/library/nginx:latest
echo 'Q6 stack started. Check podman ps and curl -I http://localhost:8094 after initialization.'
