.PHONY: help install api up down clean logs check check-app ios-sim android-emu apk serve-apk ios-device
help:
	@echo "install: Node + Flutter dependencies | api: local API (file store)"
	@echo "up: API + PostgreSQL + Redis + worker | down | clean (removes the database) | logs"
	@echo "ios-sim / android-emu: run the app on a simulator or emulator"
	@echo "apk: build the APK and share it by QR code | serve-apk: share the last APK"
	@echo "ios-device: build, install and open the app on a connected iPhone"
	@echo "check: API types + tests | check-app: flutter analyze + test"
install:
	npm ci
	cd app && flutter pub get
api:
	npm run api
up:
	docker compose up --build -d
down:
	docker compose down
clean:
	docker compose down --volumes
logs:
	docker compose logs -f api worker
check:
	npm run check
check-app:
	npm run check:app
ios-sim:
	npm run run:ios-sim
android-emu:
	npm run run:android-emu
apk:
	npm run install:android
serve-apk:
	npm run serve:android
ios-device:
	npm run install:ios
