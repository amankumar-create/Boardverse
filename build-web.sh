#!/usr/bin/env bash
# Build the Flutter web app and copy it into the Spring Boot static resources,
# so `mvn spring-boot:run` serves frontend + API + WebSocket on one port.
set -euo pipefail
cd "$(dirname "$0")"
(cd app && flutter build web --release --pwa-strategy=none)
rm -rf src/main/resources/static
mkdir -p src/main/resources/static
cp -r app/build/web/. src/main/resources/static/
echo "Flutter web build copied to src/main/resources/static — now run: mvn spring-boot:run"
