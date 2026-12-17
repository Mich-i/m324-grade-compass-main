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

- [ ] R1 Tests: Backend- und Frontend-Tests laufen bei jedem Push. Stand: Jobs `backend-test` und `frontend-test` laufen bei jedem Push und sind grün (Schritt 1). Dass ein roter Test das Veröffentlichen verhindert, kommt mit den Publish-Jobs (`needs`).
- [x] R2 Linting: Checkstyle, PMD, SpotBugs (Backend) und ESLint (Frontend). Stand: erfüllt (Schritt 2). Jeder Befund macht den Job rot.
- [x] R3 Backend Image nach ghcr.io, Tag = Commit-SHA. Stand: erfüllt (Schritt 3). Auf `main` wird `ghcr.io/mich-i/m324-grade-compass-main/backend` mit den Tags `<commit-sha>` und `latest` gepusht.
- [ ] R4 Remote Server mit `deploy/compose.yaml`, Deploy per SSH. Stand: offen.
- [ ] R5 GitHub Pages, Frontend nutzt das Backend auf dem Server. Stand: offen.
- [ ] R6 Veröffentlichen nur auf `main` und nur nach erfolgreichen Jobs. Stand: offen.
- [x] R7 Nur `make` im Workflow. Stand: erfüllt für alle vier Jobs (Schritte 1 und 2). Auch die drei Backend-Linter laufen über eigene Make-Targets.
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

## Schritt 2: Linting

### Aufgabe

Das Backend wird mit Checkstyle, PMD und SpotBugs geprüft, das Frontend mit ESLint.
Jeder Befund lässt den Job scheitern. Danach werden alle Befunde im Code behoben.

### Warum

- Tests prüfen, ob der Code das Richtige tut. Linter prüfen, wie er geschrieben ist:
  unbenutzter Code, Debug-Ausgaben, falsche Namen, gefährliche Muster.
- Ein Linter, der nur warnt, wird ignoriert. Darum ist jeder Befund ein Fehler.
  So kommt kein neuer Befund mehr in `main`.
- Zuerst wurde der rote Stand gepusht (Tools eingerichtet, Befunde noch im Code).
  So sieht man, dass die Tools die Fehler wirklich finden. Erst danach wurde aufgeräumt.

### Die drei Backend-Tools

| Tool | Prüft | Arbeitet auf |
|---|---|---|
| Checkstyle | Schreibweise: Namen, Imports, Leerzeichen, Zeilenlänge, Sichtbarkeit von Feldern | Quelltext (`.java`) |
| PMD | Code-Muster: unbenutzter Code, `System.out`, leere `catch`-Blöcke, Felder, die `final` sein könnten | Quelltext, mit Typ-Infos aus den kompilierten Klassen |
| SpotBugs | Wahrscheinliche Fehler: ungelesene Felder, veränderbare statische Felder, nach aussen offene interne Daten | Bytecode (`.class`) |

Unterschied zu SonarQube: Die drei Tools laufen direkt im Maven-Build, ohne Server.
Sie entscheiden nur «Befund ja oder nein» und brechen den Build ab.
SonarQube ist ein Server mit Weboberfläche. Es nutzt viele ähnliche Regeln, zeigt aber zusätzlich
Coverage, Verlauf über die Zeit und Qualitäts-Schwellen (Quality Gate) für das ganze Projekt.
SonarQube läuft bei uns lokal mit `make linting`, die drei Tools laufen in der Pipeline.

### Umsetzung

Dateien:

- `backend/pom.xml`: Plugins `maven-checkstyle-plugin` 3.6.0 (mit Checkstyle 14.5.0),
  `maven-pmd-plugin` 3.28.0 (mit PMD 7.30.0) und `spotbugs-maven-plugin` 4.10.5.0.
  Alle drei laufen mit Java 25. Geprüft wird nur `src/main`, nicht die Tests.
- `backend/config/checkstyle/checkstyle.xml`: eigene, schlanke Regeln (Namen, Imports, Sichtbarkeit,
  Zeilenlänge 120, Leerzeichen). Keine Javadoc-Pflicht.
- `backend/config/pmd/ruleset.xml`: eigenes Ruleset mit `UnusedLocalVariable`, `UnusedPrivateField`,
  `SystemPrintln`, `EmptyCatchBlock`, `MutableStaticState`, `LooseCoupling`, `UnnecessaryImport`
  und einigen weiteren Regeln (`ImmutableField`, `UseDiamondOperator`, `FieldNamingConventions`).
- `backend/config/spotbugs/exclude.xml`: eine Ausnahme. SpotBugs meldet `EI_EXPOSE_REP2`, wenn ein
  Controller oder Service eine Spring-Bean im Konstruktor speichert. Das ist bei Spring gewollt.
- `frontend/eslint.config.js`: Die Regeln, die vorher auf `warn` standen, stehen jetzt auf `error`.
- `Makefile` und `.github/workflows/pipeline.yml`: neue Targets und neuer Job.

Neue Make-Targets:

| Target | Befehl |
|---|---|
| `backend-checkstyle` | `./mvnw -B checkstyle:check` |
| `backend-pmd` | `./mvnw -B compile pmd:check` |
| `backend-spotbugs` | `./mvnw -B compile spotbugs:check` |
| `backend-lint` | alle drei nacheinander, ohne Tests |
| `check` | backend-test, backend-lint, frontend-test, frontend-lint |

Entscheid ESLint: Die Regeln stehen auf `error`, statt `--max-warnings 0` an den Befehl zu hängen.
Begründung: Die Konfiguration sagt dann selbst, was ein Fehler ist. Editor, `npm run lint` und
Pipeline zeigen dasselbe. Mit `--max-warnings 0` wären Warnungen im Editor gelb, in der Pipeline aber
trotzdem ein Abbruch. Das ist verwirrend, und wer `npm run lint` direkt aufruft, sieht grün.

Der Job im Workflow hat für jedes Tool einen eigenen Schritt:

```yaml
- run: make backend-checkstyle
- if: success() || failure()
  run: make backend-pmd
- if: success() || failure()
  run: make backend-spotbugs
```

Normalerweise bricht ein Job beim ersten roten Schritt ab. `if: success() || failure()` lässt die
nächsten Tools trotzdem laufen. So sieht man in einem Run die Befunde aller drei Tools.
Die Reports (`checkstyle-result.xml`, `pmd.xml`, `spotbugsXml.xml`) werden als Artifact
`backend-lint-reports` hochgeladen.

Welches Tool welchen Befund gefunden hat (roter Stand):

| Befund | Ort | Checkstyle | PMD | SpotBugs |
|---|---|---|---|---|
| `System.out.println` statt Logger | GradeService | | SystemPrintln | |
| unbenutzte lokale Variable `unusedVariable` | GradeService | UnusedLocalVariable | | |
| unbenutztes Feld `unusedCounter` | GradeService | | ImmutableField | URF_UNREAD_FIELD |
| roher Typ `new ArrayList()` | GradeService | | UseDiamondOperator | |
| `public static` Feld `DEFAULT_COMMENT` | GradeService | VisibilityModifier, StaticVariableName | MutableStaticState, FieldNamingConventions | MS_SHOULD_BE_FINAL |
| Wildcard-Import `java.util.*` | GradeService | AvoidStarImport | | |
| unbenutzter Import `IOException` | GradeController | UnusedImports | UnnecessaryImport | |
| Wildcard-Imports | Controller, Grade, Subject | AvoidStarImport | | |
| `public String Comment` | Grade | VisibilityModifier, MemberName | FieldNamingConventions | NM_FIELD_NAMING_CONVENTION, URF_UNREAD_PUBLIC_OR_PROTECTED_FIELD |
| Feld `Id` grossgeschrieben | Grade, Subject | MemberName | FieldNamingConventions | |
| nicht-finale Felder `repository`, `service` | GradeService, GradeController | | ImmutableField | |
| fehlende Leerzeichen bei `{ }` | Grade, Subject | WhitespaceAround, WhitespaceAfter | | |
| Tabs statt Leerzeichen | GradeCompassApplication | FileTabCharacter | | |
| Array wird ungeschützt gespeichert | CorsConfig | | | EI_EXPOSE_REP2 |

Zwei Dinge sind dabei aufgefallen:

- PMD meldet `unusedVariable` und `unusedCounter` nicht als unbenutzt. PMD 7 ignoriert absichtlich
  Namen, die mit `unused` oder `ignored` beginnen. Und `UnusedPrivateField` übergeht Felder in Klassen
  mit Annotation (hier `@Service`). Darum prüft zusätzlich Checkstyle mit `UnusedLocalVariable`.
  Das unbenutzte Feld findet SpotBugs.
- Jedes Tool findet andere Dinge. Erst alle drei zusammen decken die Liste ab.

Behebung (je Thema ein Commit):

- GradeService: SLF4J-Logger statt `System.out`, unbenutzte Variable und unbenutztes Feld entfernt,
  `List<GradeResponse>` mit `new ArrayList<>()`, `DEFAULT_COMMENT` ist `private static final`,
  Imports einzeln statt `java.util.*`.
- Controller: unbenutzter Import entfernt, Wildcard-Imports aufgelöst.
- Grade und Subject: `Id` heisst `id`, `Comment` heisst `comment` (privat, mit Getter und Setter).
  Die Spaltennamen bleiben gleich, weil Spring Feldnamen in Kleinbuchstaben umwandelt
  (`grade(grade_value, id, subject_id, comment)`, `subject(id, name)`). Das JSON bleibt auch gleich,
  weil die API nicht die Entities ausgibt, sondern die Records `GradeResponse` und `SubjectResponse`.
- `repository` und `service` sind `final` (Konstruktor-Injection).
- CorsConfig speichert eine Kopie des Arrays (`allowedOrigins.clone()`).
- GradeCompassApplication: Tabs durch Leerzeichen ersetzt.
- Frontend: alle «Lint-Demo»-Stellen entfernt (`any`, `==`, `console.log`, leere Methode,
  unbenutzte Variablen und Imports).
- `grades.ts`: Die Behelfslösung `if (!created.id)` ist weg. Seit Schritt 1 gibt das Backend
  einen Fehler beim Speichern als HTTP-Fehler zurück. Der `error`-Zweig zeigt dann
  «Note konnte nicht gespeichert werden.» an.
- `onRowClick` im Dashboard wurde gelöscht. Der Fachname in der Tabelle ist schon ein Link auf
  `/grades?subject=<id>`. Eine anklickbare Tabellenzeile wäre doppelt und mit der Tastatur
  schlecht bedienbar.
- `main.ts`: kein `console.error` mehr. Schlägt der Start der App fehl, meldet der Browser das
  abgelehnte Promise selbst in der Konsole. Der Fehler geht also nicht verloren.

Die bestehenden Tests wurden nicht geändert und sind weiter grün.

### Kontrolle

Lokal:

```bash
make backend-lint      # alle drei Backend-Tools
make -k backend-lint   # -k: auch nach einem roten Tool weitermachen
make frontend-lint
make check             # alles
```

Erwartet: «You have 0 Checkstyle violations», PMD ohne Befund, «BugInstance size is 0»,
ESLint «All files pass linting».

Auf GitHub, Tab Actions:

- Der Run hat jetzt vier Jobs. Neu ist «Backend-Linting (Checkstyle, PMD, SpotBugs)».
- Der erste Run auf `ci/linting` ist rot: Im Backend-Linting sind alle drei Schritte rot,
  dazu Frontend-Linting. Die Tests sind grün.
- Der letzte Run auf `ci/linting` und der Run auf `main` sind grün.
- Im Run liegt das Artifact `backend-lint-reports` mit den drei XML-Reports.

### Begriffe

- Linter: ein Programm, das Code ohne Ausführen auf Stil und typische Fehler prüft (statische Analyse).
- Regel / Ruleset: eine einzelne Prüfung bzw. eine Liste von Prüfungen, die man ein- und ausschalten kann.
- Befund (Violation): eine Stelle, die gegen eine Regel verstösst.
- False Positive (Fehlalarm): ein Befund, der im konkreten Fall kein Problem ist. Man schliesst ihn
  gezielt aus und begründet es, statt das Tool abzuschalten.
- Bytecode: der kompilierte Java-Code in den `.class`-Dateien. SpotBugs prüft diesen statt den Quelltext.
- `if: success() || failure()`: ein Schritt läuft, auch wenn ein früherer Schritt rot war
  (aber nicht, wenn der Run abgebrochen wurde).
- Logger (SLF4J): schreibt Meldungen mit Zeit, Stufe (INFO, WARN, ERROR) und Klasse.
  Anders als `System.out` lässt er sich pro Umgebung ein- und ausschalten.
- Konstruktor-Injection: Spring übergibt Abhängigkeiten im Konstruktor. Die Felder können dann `final` sein.

## Schritt 3: Backend-Image

### Aufgabe

Das Backend wird als Docker Image gebaut und nach `ghcr.io` (GitHub Container Registry) gepusht.
Jedes Image lässt sich einem Commit zuordnen: Der Tag ist der Commit-SHA.
Dazu bekommt das Backend einen Health-Endpoint (`/actuator/health`), damit man später prüfen kann,
ob der Container läuft.

### Warum

- Ein Image enthält alles, was das Backend zum Laufen braucht. Der Server muss kein Java und
  kein Maven installiert haben, nur Docker.
- Nur JRE und fertiges jar, kein Multi-Stage-Build mehr: Kompiliert und getestet wird schon in der
  Pipeline mit Maven. Das jar, das die Tests bestanden hat, kommt unverändert ins Image.
  Ein Multi-Stage-Build würde alles im Image noch einmal kompilieren. Das dauert länger, braucht den
  Maven-Cache im Docker-Build und baut am Ende ein anderes jar als das geprüfte.
  Das Image ist zudem kleiner, weil es nur die JRE enthält (kein JDK, kein Maven).
- Das Passwort gehört nicht ins Image: Alles, was mit `ARG` oder `ENV` ins Image kommt, kann jeder
  lesen, der das Image hat. `docker inspect <image>` zeigt die `ENV`-Werte, `docker history <image>`
  zeigt die Build-Schritte samt Build-Argumenten. Das Image liegt in einer Registry und wird verteilt.
  Darum stehen im Image nur `DB_URL` und `DB_USER`. `DB_PASSWORD` setzt erst der Server beim Start
  des Containers (aus seiner `.env`).
- Zwei Tags:
  - `<commit-sha>` ist eindeutig und ändert sich nie. Damit weiss man genau, welcher Code läuft,
    und kann gezielt auf einen früheren Stand zurück (R8).
  - `latest` zeigt immer auf das neueste Image von `main`. Praktisch zum Ausprobieren,
    aber nicht eindeutig.
- Nur auf `main` pushen: Auf Feature-Branches wird das Image nur gebaut. So sieht man, ob der Build
  klappt, aber unfertiger Code landet nicht in der Registry und überschreibt nicht `latest`.
- `needs`: Der Job läuft erst, wenn Tests und Linting grün sind. Ein rotes Ergebnis verhindert das Image.

### Umsetzung

Dateien:

- `backend/pom.xml`: neue Dependency `spring-boot-starter-actuator`.
- `backend/src/main/resources/application.properties`: nur `health` ist freigegeben, ohne Details.

  ```properties
  management.endpoints.web.exposure.include=health
  management.endpoint.health.show-details=never
  management.endpoint.health.show-components=never
  ```

- `backend/src/test/java/.../ActuatorHealthTest.java`: neuer Test, `GET /actuator/health` gibt 200
  und `"status": "UP"` zurück, ohne Details.
- `backend/Dockerfile`: nur noch JRE und jar.

  ```dockerfile
  FROM eclipse-temurin:25-jre
  ARG DB_URL=jdbc:postgresql://localhost:5432/gcdb
  ARG DB_USER=gcdbUser
  ENV DB_URL=$DB_URL
  ENV DB_USER=$DB_USER
  WORKDIR /app
  COPY target/grade-compass-*.jar app.jar
  EXPOSE 8080
  ENTRYPOINT ["java", "-jar", "app.jar"]
  ```

- `backend/.dockerignore`: Vorher war ganz `target/` ausgeschlossen, dann findet `COPY` das jar nicht.
  Jetzt ist `target/*` ausgeschlossen und nur das jar erlaubt (`!target/grade-compass-*.jar`).
  Auf das Muster passt genau ein jar (`grade-compass-0.0.1-SNAPSHOT.jar`; die Datei `.jar.original`
  von Spring Boot passt nicht, weil sie nicht auf `.jar` endet).
- `Makefile`: neue Variablen und Targets.
- `.github/workflows/pipeline.yml`: `env` auf Workflow-Ebene und neuer Job `image`.

Make-Variablen (alle mit `?=`, also von aussen überschreibbar):

| Variable | Wert |
|---|---|
| `REGISTRY` | `ghcr.io` |
| `REPOSITORY` | `GITHUB_REPOSITORY` aus GitHub Actions, sonst `mich-i/m324-grade-compass-main`, immer klein geschrieben |
| `IMAGE` | `$(REGISTRY)/$(REPOSITORY)/backend` |
| `IMAGE_TAG` | `GITHUB_SHA` aus GitHub Actions, sonst `git rev-parse HEAD` |
| `DB_URL`, `DB_USER` | Standardwerte wie im Dockerfile |

Kleinbuchstaben sind nötig, weil Docker keine Grossbuchstaben im Image-Namen erlaubt.
Der GitHub-Benutzer heisst aber `Mich-i`.

Make-Targets:

| Target | Was es tut |
|---|---|
| `backend-package` | `./mvnw -B package -DskipTests`, baut das jar |
| `image` | hängt von `backend-package` ab, `docker build` mit Build-Args, Labels und den Tags `<sha>` und `latest` |
| `registry-login` | `docker login` mit `--password-stdin`, Token und User aus Umgebungsvariablen |
| `image-push` | pusht beide Tags |
| `docker` | Unterrichtsaufgabe, baut neu zuerst das jar und dann `grade-compass-backend:latest` |

Das Login, ohne dass das Token im Log erscheint:

```make
registry-login:
	@echo "$$REGISTRY_TOKEN" | docker login $(REGISTRY) -u "$$REGISTRY_USER" --password-stdin
```

`@` unterdrückt die Ausgabe des Befehls. `$$REGISTRY_TOKEN` liest die Umgebungsvariable erst in der
Shell, Make setzt den Wert also nicht in den Befehl ein. Über `--password-stdin` steht das Token nicht
in der Prozessliste. GitHub ersetzt Secrets im Log zusätzlich durch `***`.

Die Labels verbinden das Image mit dem Repository und dem Commit:

- `org.opencontainers.image.source=https://github.com/mich-i/m324-grade-compass-main`:
  GitHub ordnet das Package damit dem Repository zu.
- `org.opencontainers.image.revision=<sha>`: der Commit, aus dem das Image gebaut wurde.

Der Job im Workflow:

```yaml
image:
  name: Backend-Image
  needs: [backend-test, backend-lint, frontend-test, frontend-lint]
  permissions:
    contents: read
    packages: write
  steps:
    - uses: actions/checkout@v5
    - uses: actions/setup-java@v5   # wie bei den anderen Backend-Jobs
    - run: make image
    - if: github.ref_name == 'main'
      run: make registry-login
      env:
        REGISTRY_TOKEN: ${{ secrets.GITHUB_TOKEN }}
        REGISTRY_USER: ${{ github.actor }}
    - if: github.ref_name == 'main'
      run: make image-push
```

`GITHUB_TOKEN` und `packages: write`: GitHub erzeugt für jeden Run automatisch ein Token
(`secrets.GITHUB_TOKEN`). Man muss es nicht selbst anlegen, und es läuft nach dem Run ab.
Was das Token darf, steht unter `permissions`. Auf Workflow-Ebene ist es nur `contents: read`.
Der Job `image` bekommt zusätzlich `packages: write`, damit er Images nach `ghcr.io` pushen darf.
Die anderen Jobs dürfen das nicht. So hat jeder Job nur die Rechte, die er braucht.

Die Workflow-Variablen `DB_URL` und `DB_USER` kommen aus den Repository-Variablen
(Settings, Secrets and variables, Actions, Tab Variables), falls dort welche gesetzt sind.
Sonst gelten die Standardwerte. Make übernimmt sie über `?=` aus der Umgebung.

Ein Punkt ist noch offen: `application.properties` enthält für `DB_PASSWORD` einen Standardwert
(das lokale Entwicklungspasswort). Dieser Wert steckt damit auch im jar und so im Image.
`docker inspect` und `docker history` zeigen ihn nicht, aber wer das jar entpackt, findet ihn.
Für den Server spielt das keine Rolle, weil dort die `.env` ein eigenes Passwort setzt.
Sauberer wäre es, den Standardwert zu entfernen (siehe Offene Punkte).

### Kontrolle

Lokal (Docker muss laufen):

```bash
make image
docker images | grep backend          # Tags <sha> und latest
docker compose -f backend/compose.yaml up -d
docker run -d --name gc-backend-test --network backend_default -p 18080:8080 \
  -e DB_URL=jdbc:postgresql://postgres:5432/gcdb -e DB_PASSWORD=<lokales Passwort> \
  ghcr.io/mich-i/m324-grade-compass-main/backend:latest
curl http://localhost:18080/actuator/health   # {"status":"UP", ...}
curl http://localhost:18080/api/subjects      # []
docker inspect ghcr.io/mich-i/m324-grade-compass-main/backend:latest   # Env: nur DB_URL, DB_USER
docker rm -f gc-backend-test
docker compose -f backend/compose.yaml down
```

`backend_default` ist das Netzwerk, das Docker Compose für `backend/compose.yaml` anlegt.
Im selben Netzwerk erreicht der Container die Datenbank über den Service-Namen `postgres`.

Auf GitHub:

- Tab Actions, Run auf einem Branch: fünf Jobs. «Backend-Image» startet erst nach den vier Prüf-Jobs.
  Die Schritte `make registry-login` und `make image-push` sind übersprungen (grau).
- Run auf `main`: «Backend-Image» führt auch Login und Push aus.
- Repository-Startseite, rechts «Packages»: das Package `m324-grade-compass-main/backend`
  mit den Tags `<sha>` und `latest`. Der SHA-Tag ist der Merge-Commit auf `main`.

### Begriffe

- Image: eine unveränderliche Vorlage mit Programm und allem, was es braucht. Daraus startet man Container.
- Container: ein laufendes Image.
- Registry: ein Speicher für Images, hier `ghcr.io` (GitHub Container Registry).
- Package: so heisst ein Image auf GitHub, sichtbar unter «Packages».
- Tag: ein Name für eine Version eines Images, z. B. `:latest` oder `:<sha>`.
- JRE / JDK: Java Runtime Environment (nur ausführen) bzw. Java Development Kit (auch kompilieren).
- `ARG` / `ENV`: Build-Argument (nur beim Bauen) bzw. Umgebungsvariable (im laufenden Container).
  Beide sind im Image sichtbar.
- `.dockerignore`: legt fest, welche Dateien Docker beim Bauen nicht mitschickt (Build-Kontext).
- Actuator: Spring-Boot-Modul für Betriebs-Endpoints, hier `/actuator/health`.
- `needs`: Ein Job startet erst, wenn die genannten Jobs erfolgreich waren.
- `GITHUB_TOKEN`: automatisches, kurzlebiges Token pro Run. Seine Rechte stehen unter `permissions`.
- Label: eine Zusatzinformation am Image (Schlüssel und Wert), z. B. Quelle und Commit.

## Offene Punkte / manuell zu erledigen

- Standardpasswort aus `application.properties` entfernen (`${DB_PASSWORD}` ohne Standardwert).
  Lokal liefert Spring Boot die Verbindungsdaten über `spring-boot-docker-compose` ohnehin aus
  `backend/compose.yaml`. Das sollte vor dem Server-Deploy entschieden werden.

- GitHub CLI (`gh`) installieren und mit `gh auth login` anmelden.
  Dann lassen sich Runs auch im Terminal verfolgen (`gh run watch`, `gh run view --log-failed`).
- Teamkollegen informieren, dass sie nach der Umstellung der Zeilenenden `git pull` machen
  (siehe «Zeilenenden vereinheitlichen»).
- ESLint meldet Warnungen, bricht aber nicht ab. Sobald die «Lint-Demo»-Stellen behoben sind,
  sollen Warnungen den Job rot machen.
- Das lokale Standardpasswort der Datenbank steht in der README, in `backend/compose.yaml`
  und als Fallback in `application.properties`. Für den Server muss es über die `.env` ersetzt werden (späterer Schritt).
