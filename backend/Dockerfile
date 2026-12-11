FROM eclipse-temurin:21-jre-jammy@sha256:a1f290685211bdddc1bae17d9de360807e6e2c21db84111d9420416786905e9c

WORKDIR /app
COPY target/etutor-backend-*.jar /app/etutor-backend.jar

USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/etutor-backend.jar"]
