
FROM eclipse-temurin:17-jdk AS build
WORKDIR /app

COPY .mvn .mvn
COPY mvnw pom.xml ./
RUN ./mvnw dependency:go-offline -B

COPY src src
RUN ./mvnw package -DskipTests -B


FROM eclipse-temurin:17-jre
RUN apt-get update && apt-get upgrade -y && rm -f /usr/bin/pebble
WORKDIR /app
COPY --from=build /app/target/*.jar app.jar

USER 10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
