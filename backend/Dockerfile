FROM eclipse-temurin:21-jre-jammy

WORKDIR /app
COPY target/etutor-backend-*.jar /app/etutor-backend.jar

USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/etutor-backend.jar"]
