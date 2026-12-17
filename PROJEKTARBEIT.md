# Projektarbeit M324: CI/CD-Pipeline für den Notenkompass

## Ziel

Der Notenkompass bekommt eine automatische CI/CD-Pipeline auf GitHub.
Bei jedem Push werden die Tests und das Linting ausgeführt.
Nur wenn alles grün ist und der Push auf `main` geht, wird veröffentlicht:
das Backend als Docker Image auf einem eigenen Server, das Frontend auf GitHub Pages.

## Pipeline

```
git push -> Tests -> Linting -> Backend Image -> Remote Server (Backend)
                             -> Build         -> GitHub Pages (Frontend)
```

Alle Jobs stehen in einer Datei: `.github/workflows/pipeline.yml` (Name `Pipeline`).

## Anforderungen und Stand

- [ ] R1 Tests: Backend- und Frontend-Tests laufen bei jedem Push. Stand: Jobs `backend-test` und `frontend-test` sind eingerichtet (Schritt 1). Dass ein roter Test das Veröffentlichen verhindert, kommt mit den Publish-Jobs.
- [ ] R2 Linting: Checkstyle, PMD, SpotBugs (Backend) und ESLint (Frontend). Stand: ESLint läuft (Schritt 1). Die Backend-Tools fehlen noch.
- [ ] R3 Backend Image nach ghcr.io, Tag = Commit-SHA. Stand: offen.
- [ ] R4 Remote Server mit `deploy/compose.yaml`, Deploy per SSH. Stand: offen.
- [ ] R5 GitHub Pages, Frontend nutzt das Backend auf dem Server. Stand: offen.
- [ ] R6 Veröffentlichen nur auf `main` und nur nach erfolgreichen Jobs. Stand: offen.
- [x] R7 Nur `make` im Workflow. Stand: erfüllt für die bestehenden Jobs (Schritt 1).
- [ ] R8 Deployments in GitHub Environments sichtbar, Rückkehr zu einem früheren Stand möglich. Stand: offen.

## Schritt 1: Prüfen (Tests und ESLint)

### Aufgabe

Bei jedem Push sollen automatisch die Backend-Tests, die Frontend-Tests und ESLint laufen.
Dazu kommen Aufräumarbeiten: die alte GitLab-Konfiguration entfernen, die README aktualisieren
und den JaCoCo-Report schon beim Testen erzeugen.

### Warum

- Tests vor dem Deploy: Ein Fehler soll auffallen, bevor er auf dem Server oder auf Pages landet.
  Was nicht geprüft ist, wird später nicht veröffentlicht.
- Jeder Push, auch auf Feature-Branches: Man sieht schon vor dem Merge, ob ein Branch kaputt ist.
- Nur `make` im Workflow: Lokal und in der Pipeline laufen genau dieselben Befehle.
  Wer `make check` lokal ausführt, weiss, was die Pipeline tun wird.
  Ändert sich ein Befehl, ändert man ihn nur an einer Stelle, im Makefile.
- Drei parallele Jobs: Das geht schneller, und man sieht sofort, welcher Teil rot ist.
- JaCoCo in der Phase `test`: So erzeugt schon `make backend-test` den Coverage-Report,
  und die Pipeline kann ihn als Artifact hochladen.

### Umsetzung

Geänderte und neue Dateien:

- `.gitlab-ci.yml` gelöscht. Das Projekt läuft auf GitHub, nicht auf GitLab.
- `README.md`: Abschnitt SonarQube aktualisiert, Verweis auf diese Datei.
- `backend/pom.xml`: Execution `report` von JaCoCo in die Phase `test` verschoben.
- `backend/mvnw`: als ausführbar markiert. Sonst meldet der Linux-Runner bei `./mvnw` «Permission denied».
- `Makefile`: neue Targets.
- `.github/workflows/pipeline.yml`: neuer Workflow.

Neue Make-Targets:

| Target | Befehl | Zweck |
|---|---|---|
| `backend-test` | `cd backend && ./mvnw -B test` | Backend-Tests, JaCoCo-Report |
| `test` | Alias für `backend-test` | bleibt für alte Gewohnheiten |
| `frontend-install` | `cd frontend && npm ci` | Abhängigkeiten genau nach `package-lock.json` |
| `frontend-test` | `cd frontend && npm test -- --watch=false` | Vitest headless, ohne Watch-Mode |
| `frontend-lint` | `cd frontend && npm run lint` | ESLint |
| `check` | backend-test, frontend-test, frontend-lint | alles nacheinander, wie die Pipeline |

`-B` heisst Batch-Mode: Maven fragt nichts und gibt keine Fortschrittsbalken aus. Das macht das Log lesbar.

Ausschnitt aus dem Workflow (Job `backend-test`):

```yaml
- uses: actions/setup-java@v5
  with:
    distribution: temurin
    java-version: "25"
    cache: maven
    cache-dependency-path: backend/pom.xml

- run: make backend-test

- name: Test- und Coverage-Reports hochladen
  if: always()
  uses: actions/upload-artifact@v5
  with:
    name: backend-test-reports
    path: |
      backend/target/surefire-reports
      backend/target/site/jacoco
    retention-days: 7
```

`if: always()` sorgt dafür, dass die Reports auch hochgeladen werden, wenn ein Test fehlschlägt.
Gerade dann braucht man sie.

Die Frontend-Jobs nutzen Node 26 (Modulvorgabe, `package.json` verlangt keine Version)
und den npm-Cache mit `frontend/package-lock.json`.

Trigger: `push` auf alle Branches und `workflow_dispatch` (manueller Start im Tab Actions).
Rechte: `permissions: contents: read`. Der Workflow darf den Code lesen, sonst nichts.

### Kontrolle

Lokal:

```bash
make frontend-install
make check
```

Erwartet: alle Backend-Tests grün, alle Frontend-Tests grün, ESLint ohne Fehler (Warnungen sind erlaubt).
Der Coverage-Report liegt danach in `backend/target/site/jacoco/index.html`.

Auf GitHub, Tab Actions:

- Pro Push erscheint ein Run «Pipeline» mit drei Jobs: Backend-Tests, Frontend-Tests, Frontend-Linting (ESLint).
- Alle drei Jobs starten gleichzeitig und sind grün.
- Unten im Run steht das Artifact `backend-test-reports` zum Herunterladen (7 Tage lang).
- Mit «Run workflow» lässt sich die Pipeline auch von Hand starten.

Erfahrung aus dem ersten Run: Der Job Backend-Tests war rot, obwohl der Code in Ordnung war.
Im Log stand `wget: Failed to fetch .../apache-maven-3.10.0-bin.zip`.
Der Maven Wrapper (`./mvnw`) lädt Maven beim ersten Aufruf herunter, und dieser Download ist kurz fehlgeschlagen.
Lösung: im Run oben rechts «Re-run failed jobs». Danach war der Job grün.
Merke: Zuerst das Log lesen. Ein roter Job kann auch eine Störung von aussen sein (Netzwerk, Maven Central).
Dann hilft ein Re-run, und man muss nichts am Code ändern.

### Begriffe

- Workflow: eine YAML-Datei in `.github/workflows/`, die GitHub Actions bei einem Ereignis ausführt.
- Trigger (`on:`): das Ereignis, das den Workflow startet, zum Beispiel `push`.
- Job: eine Gruppe von Schritten, die auf einer eigenen virtuellen Maschine (Runner) läuft. Jobs laufen parallel, ausser man verknüpft sie mit `needs`.
- Step: ein einzelner Schritt in einem Job, entweder `uses:` (fertige Action) oder `run:` (Befehl).
- Action (`uses:`): ein fertiger Baustein, zum Beispiel `actions/checkout` zum Auschecken des Codes.
- Runner: die Maschine, auf der ein Job läuft, hier `ubuntu-latest`.
- Cache: gespeicherte Abhängigkeiten (Maven, npm), damit der nächste Run sie nicht neu herunterladen muss.
- Artifact: eine Datei oder ein Ordner, den ein Job hochlädt und den man nach dem Run herunterladen kann.
- `permissions`: die Rechte des automatischen GitHub-Tokens im Workflow. So wenig wie möglich.
- `workflow_dispatch`: erlaubt, einen Workflow von Hand zu starten.
- Batch-Mode (`-B`): Maven läuft ohne Rückfragen und ohne Fortschrittsanzeige.
- `npm ci`: installiert genau die Versionen aus `package-lock.json`. Das ist reproduzierbar, anders als `npm install`.
- Headless: Tests laufen ohne sichtbaren Browser, hier mit jsdom.
- JaCoCo: misst, welche Codezeilen und Verzweigungen die Tests durchlaufen (Coverage).

## Zwischenschritt: Zeilenenden vereinheitlichen

### Das Problem

Windows beendet eine Textzeile mit zwei Zeichen (CRLF), Linux und macOS mit einem (LF).
Im Repository lagen 76 Dateien mit CRLF und einige mit LF. Das hat drei Folgen:

- Ein Commit kann jede Zeile einer Datei als geändert zeigen, obwohl nur die Zeilenenden anders sind.
  Genau das ist im Commit `8e7b015` passiert (79 Dateien, fast nur Zeilenenden).
- Diffs und Merge-Konflikte werden unübersichtlich.
- Skripte wie `mvnw` oder das `Makefile` laufen unter Linux mit CRLF nicht oder falsch.
  Der GitHub-Runner ist ein Linux-Rechner.

### Was `.gitattributes` macht

`.gitattributes` sagt Git, wie es Dateien behandeln soll. Die wichtigste Zeile ist:

```
* text=auto eol=lf
```

Git erkennt selbst, ob eine Datei Text ist. Textdateien speichert es im Repository immer mit LF
und schreibt sie auch beim Auschecken mit LF, egal auf welchem Betriebssystem.
Ausnahmen: `*.cmd` und `*.bat` (Windows-Skripte wie `mvnw.cmd`) bekommen `eol=crlf`.
Binärdateien wie `favicon.ico` werden nie umgewandelt.

Die Regel gilt erst ab dem nächsten Speichern einer Datei. Darum wurden alle Dateien einmal mit
`git add --renormalize .` neu eingelesen. Das steht allein im Commit «Normalize line endings to LF».
Dort ändern sich nur Zeilenenden, kein Inhalt (Kontrolle: `git show --stat --ignore-cr-at-eol` zeigt nichts).

### Was Teamkollegen tun müssen

1. Eigene Änderungen vorher committen oder mit `git stash` beiseitelegen.
2. `git pull` auf `main`.
3. Falls man vorher gestasht hat: `git stash pop`.

Zeigt `git status` danach Dateien als geändert, obwohl man nichts daran gemacht hat,
sind es nur alte Zeilenenden im eigenen Arbeitsordner. Dann hilft:

```bash
git add --renormalize .
git status
```

Bleiben die Dateien als geändert stehen und hat man sicher keine eigenen Änderungen darin,
holt `git checkout -- <datei>` die Fassung aus dem Repository.
Bei einem Merge-Konflikt, der nur aus Zeilenenden besteht: die eigene Fassung behalten und erneut
`git add --renormalize .` ausführen.

Kontrolle: `git ls-files --eol` zeigt in der ersten Spalte überall `i/lf`
(ausser bei Binärdateien).

## Offene Punkte / manuell zu erledigen

- GitHub CLI (`gh`) installieren und mit `gh auth login` anmelden.
  Dann lassen sich Runs auch im Terminal verfolgen (`gh run watch`, `gh run view --log-failed`).
- Teamkollegen informieren, dass sie nach der Umstellung der Zeilenenden `git pull` machen
  (siehe «Zeilenenden vereinheitlichen»).
- ESLint meldet Warnungen, bricht aber nicht ab. Sobald die «Lint-Demo»-Stellen behoben sind,
  sollen Warnungen den Job rot machen.
- Das lokale Standardpasswort der Datenbank steht in der README, in `backend/compose.yaml`
  und als Fallback in `application.properties`. Für den Server muss es über die `.env` ersetzt werden (späterer Schritt).
