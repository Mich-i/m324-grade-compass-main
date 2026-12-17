.PHONY: test test-backend test-frontend clean coverage eslint checkstyle pmd spotbugs docker docker-clean

test: test-backend test-frontend

test-backend:
	cd backend && ./mvnw test

test-frontend:
	cd frontend && npm test -- --watch=false

clean:
	cd backend && ./mvnw clean
	cd frontend && rm -rf dist

coverage:
	cd backend && ./mvnw verify

eslint:
	cd frontend && npm run lint

checkstyle:
	cd backend && ./mvnw checkstyle:check

pmd:
	cd backend && ./mvnw pmd:check

spotbugs:
	cd backend && ./mvnw spotbugs:check

docker:
	docker build -t grade-compass-backend:latest ./backend

docker-clean:
	docker compose -f backend/compose.yaml down
	docker rmi grade-compass-backend:latest
