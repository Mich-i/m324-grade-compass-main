SONAR_HOST_URL ?= http://sonarqube:9000
SONAR_NETWORK ?= sonar-net
SONAR_TOKEN ?=

.PHONY: check test backend-test backend-lint backend-checkstyle backend-pmd backend-spotbugs \
	frontend-install frontend-test frontend-lint \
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

docker:
	docker build -t grade-compass-backend:latest ./backend

docker-clean:
	docker rm -f grade-compass-backend
	docker compose -f backend/compose.yaml down
	docker rmi grade-compass-backend:latest
