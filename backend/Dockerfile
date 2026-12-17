# Backend-Image: nur JRE und das fertige jar.
# Das jar wird vorher mit Maven gebaut (make backend-package), nicht im Image.
FROM eclipse-temurin:25-jre

# Standardwerte fuer die Datenbank-Verbindung. Das Passwort (DB_PASSWORD) gehoert nicht ins Image,
# es wird erst beim Start des Containers als Umgebungsvariable gesetzt.
ARG DB_URL=jdbc:postgresql://localhost:5432/gcdb
ARG DB_USER=gcdbUser
ENV DB_URL=$DB_URL
ENV DB_USER=$DB_USER

WORKDIR /app
COPY target/grade-compass-*.jar app.jar

EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
