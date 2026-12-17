SONAR_HOST_URL ?= http://sonarqube:9000
SONAR_NETWORK ?= sonar-net
SONAR_TOKEN ?=

# Backend-Image (ghcr.io). Alle Werte lassen sich von aussen ueberschreiben,
# z. B. make image IMAGE_TAG=test. In GitHub Actions kommen GITHUB_REPOSITORY und GITHUB_SHA vom Runner.
REGISTRY ?= ghcr.io
REPOSITORY ?= $(shell echo "$(or $(GITHUB_REPOSITORY),mich-i/m324-grade-compass-main)" | tr '[:upper:]' '[:lower:]')
IMAGE = $(REGISTRY)/$(REPOSITORY)/backend
IMAGE_TAG ?= $(or $(GITHUB_SHA),$(shell git rev-parse HEAD))

# Standardwerte fuer die Datenbank im Image (ohne Passwort)
DB_URL ?= jdbc:postgresql://localhost:5432/gcdb
DB_USER ?= gcdbUser

.PHONY: check test backend-test backend-lint backend-checkstyle backend-pmd backend-spotbugs \
	frontend-install frontend-test frontend-lint \
	backend-package image registry-login image-push \
	clean coverage linting docker docker-clean

# Alle Pruefungen nacheinander (wie der Pipeline-Schritt "Pruefen")
check: backend-test backend-lint frontend-test frontend-lint

# Backend-Linting ohne Tests: Checkstyle, PMD und SpotBugs (nur src/main)
backend-lint: backend-checkstyle backend-pmd backend-spotbugs

# Checkstyle prueft den Quelltext, braucht keinen Build
backend-checkstyle:
	cd backend && ./mvnw -B checkstyle:check

# PMD nutzt die kompilierten Klassen fuer die Typ-Aufloesung
backend-pmd:
	cd backend && ./mvnw -B compile pmd:check

# SpotBugs prueft den Bytecode, darum zuerst kompilieren
backend-spotbugs:
	cd backend && ./mvnw -B compile spotbugs:check

# Backend-Tests im Batch-Mode, erzeugt auch den JaCoCo-Report (target/site/jacoco)
backend-test:
	cd backend && ./mvnw -B test

# Alias fuer backend-test
test: backend-test

# Frontend-Abhaengigkeiten exakt nach package-lock.json installieren
frontend-install:
	cd frontend && npm ci

# Frontend-Tests headless (Vitest mit jsdom), ohne Watch-Mode
frontend-test:
	cd frontend && npm test -- --watch=false

# ESLint fuer das Frontend
frontend-lint:
	cd frontend && npm run lint

# Backend-jar bauen (ohne Tests, die laufen im eigenen Job)
backend-package:
	cd backend && ./mvnw -B package -DskipTests

# Backend-Image bauen: JRE + fertiges jar, Tags <commit-sha> und latest
image: backend-package
	docker build \
		--build-arg DB_URL="$(DB_URL)" \
		--build-arg DB_USER="$(DB_USER)" \
		--label org.opencontainers.image.source=https://github.com/$(REPOSITORY) \
		--label org.opencontainers.image.revision=$(IMAGE_TAG) \
		-t $(IMAGE):$(IMAGE_TAG) \
		-t $(IMAGE):latest \
		./backend

# Bei der Registry anmelden. Token und User kommen aus Umgebungsvariablen,
# das Token geht ueber stdin an docker und erscheint nicht im Log.
registry-login:
	@test -n "$$REGISTRY_TOKEN" || (echo "REGISTRY_TOKEN ist nicht gesetzt" && exit 1)
	@test -n "$$REGISTRY_USER" || (echo "REGISTRY_USER ist nicht gesetzt" && exit 1)
	@echo "$$REGISTRY_TOKEN" | docker login $(REGISTRY) -u "$$REGISTRY_USER" --password-stdin

# Beide Tags in die Registry pushen
image-push:
	docker push $(IMAGE):$(IMAGE_TAG)
	docker push $(IMAGE):latest

clean:
	cd backend && ./mvnw clean

coverage:
	cd backend && ./mvnw verify
	cd backend && ./mvnw dependency:copy-dependencies -DoutputDirectory=target/dependency

linting: coverage
	docker run --rm \
		-e SONAR_HOST_URL="$(SONAR_HOST_URL)" \
		-e SONAR_TOKEN="$(SONAR_TOKEN)" \
		--network $(SONAR_NETWORK) \
		-v "$(CURDIR):/usr/src" \
		-u $$(id -u):$$(id -g) \
		sonarsource/sonar-scanner-cli

# Unterrichtsaufgabe: lokales Image ohne Registry
docker: backend-package
	docker build -t grade-compass-backend:latest ./backend

docker-clean:
	docker rm -f grade-compass-backend
	docker compose -f backend/compose.yaml down
	docker rmi grade-compass-backend:latest
