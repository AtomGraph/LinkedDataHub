# The GitHub API test server the HTTP suites version their writes to (see GitHubApiServer)
FROM maven:3.9-eclipse-temurin-21 AS maven

WORKDIR /usr/src/github-api
COPY pom.xml .
RUN mvn -B dependency:go-offline
COPY src src
RUN mvn -B package

FROM eclipse-temurin:21-jre

COPY --from=maven /usr/src/github-api/target/github-api.jar /usr/local/lib/github-api.jar

ENV PORT=8080
ENV DATA_DIR=/var/lib/github-api
ENV DEFAULT_BRANCH=main

EXPOSE 8080

ENTRYPOINT ["java", "-jar", "/usr/local/lib/github-api.jar"]
