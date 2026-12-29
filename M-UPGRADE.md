# M-UPGRADE: Java 1.8 to Java 25

## Job
- Application: Agentic Java Oracle db dep
- Component: COmp test app db check
- Stack: Java
- Build tool: Maven
- Current version: Java 1.8 (Spring Boot 2.7.18)
- Target version: Java 25 (Spring Boot 3.5.16)

## Analysis summary
- Total issues: 4 (critical 0, high 3, medium 1, low 0)
- Estimated effort: 4-8 hours; upgrade complexity: Moderate
- Deprecated APIs found: 0; breaking changes: 4; compatibility score: 70

## Analysis issues
| id | severity | category | title | file | line | description | remediation |
|---|---|---|---|---|---|---|---|
| issue-1 | high | framework-compatibility | Spring Boot 2.7.18 / Spring Framework 5.3 cannot run on Java 25 | pom.xml | 11 | Parent 2.7.18 (Spring 5.3, Hibernate 5.6) fails on Java 22+ class files. | Parent to 3.5.x, javax to jakarta, ojdbc8/ucp to ojdbc11/ucp11. |
| issue-2 | medium | build-configuration | java.version 1.8 cannot build against Spring Boot 3.5 / Java 25 | pom.xml | 21 | Release 8 cannot read Boot 3 jars. | Set java.version to 25. |
| issue-3 | high | jakarta-namespace | javax.servlet import must become jakarta.servlet | src/main/java/com/demo/resortslite/BookingController.java | 6 | javax.servlet.http.HttpSession does not exist in Servlet 6. | Import jakarta.servlet.http.HttpSession. |
| issue-4 | high | jakarta-namespace | javax.persistence imports must become jakarta.persistence | src/main/java/com/demo/resortslite/entity/Doctor.java | 3 | javax.persistence.* is not provided by Hibernate 6 / Boot 3.5. | Change the seven imports to jakarta.persistence. |

## Dependencies
- Incompatible: none.
- Upgradeable: ojdbc8 to ojdbc11 (managed by Boot 3.5); ucp to ucp11 (managed by Boot 3.5); log4j-core 2.14.1 to the Boot-managed 2.24.x (CVE-2021-44228); commons-collections 3.2.1 to 3.2.2 (deserialization CVE).
- Build tool analysis: Maven, Spring Boot parent 2.7.18 (Maven not pinned); recommended Maven 3.9.x with spring-boot-starter-parent 3.5.x. Issues: parent 2.7.18 does not run on Java 22+; java.version 1.8 is too low for Boot 3.5.

## Transformation summary
- updatesCompleted: 7
- updatesFailed: 1
- filesModified: 4
- successRate: 88
- Description: Moved the Spring Boot parent to 3.5.16, set java.version to 25, switched javax.servlet/javax.persistence imports to jakarta, moved the Oracle JDBC artifacts to the Java 11+ builds, and fixed the two CVE dependencies.

## Changes made
1. Spring Boot parent 2.7.18 to 3.5.16 (pom.xml line 11, High, framework-compatibility; issue-1). Original `<version>2.7.18</version>`, fixed `<version>3.5.16</version>`.
2. java.version 1.8 to 25 (pom.xml line 21, Medium, build-configuration; issue-2). Original `<java.version>1.8</java.version>`, fixed `<java.version>25</java.version>`.
3. HttpSession import (BookingController.java line 6, High, jakarta-namespace; issue-3). `javax.servlet.http.HttpSession` to `jakarta.servlet.http.HttpSession`.
4. Doctor entity imports (Doctor.java lines 3-9, High, jakarta-namespace; issue-4). `javax.persistence.*` to `jakarta.persistence.*`.
5. Oracle JDBC artifacts (pom.xml lines 52-62, High, dependency; issue-1). `ojdbc8` to `ojdbc11`, `ucp` to `ucp11`, versions managed by the Boot 3.5 BOM.
6. log4j-core CVE-2021-44228 (pom.xml line 36, High, security). Removed explicit `<version>2.14.1</version>`; the Boot 3.5.16 BOM manages 2.24.x.
7. commons-collections CVE (pom.xml line 46, High, security). `3.2.1` to `3.2.2`.

## Changes not made
- Remove spring.jpa.database-platform=org.hibernate.dialect.Oracle12cDialect (src/main/resources/application.properties line 16, Low, configuration). Not needed: the dialect class is deprecated in Hibernate 6 but still present and the project compiles. Changing it would alter runtime settings. Suggested approach: remove the property after testing against the Oracle database. No issue ids.

## Files changed
- pom.xml
- src/main/java/com/demo/resortslite/BookingController.java
- src/main/java/com/demo/resortslite/entity/Doctor.java
- M-UPGRADE.md

## Build, tests and target
- `mvn -B -U clean test-compile` compiled with release 25 (BUILD SUCCESS). `mvn -B -fae verify` succeeded; the project has no tests, so none ran.
- Target check: all 5 compiled classes are Java 25.
- Not run here: the application was not started, and nothing was run against the Oracle database (not available here).
- Build output was removed after the build.

## After the upgrade
- Spring Boot 2.7 to 3.5 migration: javax.* to jakarta.* (servlet, persistence) is done; Hibernate 6 and Spring Framework 6 now apply.
- Oracle driver is now ojdbc11/ucp11; verify against the real Oracle database, and consider removing the deprecated Oracle12cDialect property.
- Start the application on JDK 25 and test the booking endpoints and the Doctor entity against Oracle.
- Hardcoded datasource credentials and endpoints in application.properties are unchanged and should be externalised.
