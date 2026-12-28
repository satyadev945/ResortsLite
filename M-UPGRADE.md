# M-UPGRADE: Java 1.8 to Java 25

## Job
- Application: Java oracle testing mod
- Component: Test Java oracle mod ceck
- Stack: Java, build tool Maven
- Current version: Java 1.8 (Spring Boot 2.7.18)
- Target version: Java 25 (Spring Boot 3.5.16)

## Analysis summary
- Total issues: 4 (critical 1, high 2, medium 1, low 0)
- Estimated effort: 6-12 hours; upgrade complexity: Moderate
- Deprecated APIs found: 0; breaking changes: 4; compatibility score: 55

## Analysis issues
| id | severity | category | title | file | line | description | remediation |
|---|---|---|---|---|---|---|---|
| issue-1 | critical | framework-compatibility | Spring Boot 2.7.18 parent cannot run on Java 25 | pom.xml | 11 | Boot 2.7 / Spring 5.3 cannot read Java 25 class files; java.version was 1.8 | Parent to Boot 3.5.x, java.version 25 |
| issue-2 | high | framework-compatibility | javax.servlet import must become jakarta.servlet | src/main/java/com/demo/resortslite/BookingController.java | 6 | javax.servlet.http.HttpSession does not exist on Servlet 6 | Import jakarta.servlet.http.HttpSession |
| issue-3 | high | framework-compatibility | javax.persistence imports must become jakarta.persistence | src/main/java/com/demo/resortslite/entity/Doctor.java | 3 | Doctor entity imports javax.persistence.* | Seven imports to jakarta.persistence |
| issue-4 | medium | framework-compatibility | Hibernate Oracle12cDialect not kept by Hibernate 6 | src/main/resources/application.properties | 15 | spring.jpa.database-platform names Oracle12cDialect | Use org.hibernate.dialect.OracleDialect |

## Dependencies
- Incompatible: spring-boot-starter-parent 2.7.18 -> 3.5.x
- Upgradeable: ojdbc8 -> ojdbc11 (Boot BOM); log4j-core 2.14.1 (CVE-2021-44228) -> BOM-managed version; commons-collections 3.2.1 (CVE-2015-6420) -> 3.2.2
- Build tool analysis: Maven, Boot parent 2.7.18 with java.version 1.8; recommended Boot parent 3.5.x with java.version 25 and its managed compiler/surefire plugins.

## Transformation summary
- updatesCompleted: 7
- updatesFailed: 0
- filesModified: 5
- successRate: 100
- Description: Moved the Spring Boot parent to 3.5.16 with java.version 25, migrated javax.servlet/javax.persistence imports to jakarta, replaced the Oracle12cDialect, and switched the CVE-affected and Java-11+ dependencies to fixed versions.

## Changes made
- Spring Boot parent to 3.5.16 and java.version 25 (pom.xml, critical, framework-compatibility; issue-1): `2.7.18` / `1.8` -> `3.5.16` / `25`.
- javax.servlet to jakarta.servlet (BookingController.java line 6, high; issue-2): `import javax.servlet.http.HttpSession;` -> `import jakarta.servlet.http.HttpSession;`.
- javax.persistence to jakarta.persistence (Doctor.java lines 3-9, high; issue-3): seven imports changed to `jakarta.persistence.*`.
- Oracle dialect (application.properties line 15, medium; issue-4): `Oracle12cDialect` -> `OracleDialect`.
- log4j-core 2.14.1 -> 2.24.3 (CVE-2021-44228), pinned version removed so the Boot 3.5 BOM manages it (pom.xml, high, security).
- commons-collections 3.2.1 -> 3.2.2 (CVE-2015-6420 deserialization), the newest 3.x release in maven-metadata.xml (pom.xml, high, security).
- ojdbc8 -> ojdbc11 (BOM-managed 23.7.0.25.01), the Oracle driver for Java 11+ (pom.xml, medium, dependency).

## Changes not made
None.

## Files changed
- pom.xml
- src/main/java/com/demo/resortslite/BookingController.java
- src/main/java/com/demo/resortslite/entity/Doctor.java
- src/main/resources/application.properties
- M-UPGRADE.md

## Build, tests and target
- `mvn -B -U clean test-compile` compiled with release 25: BUILD SUCCESS. `mvn -B -fae verify` succeeded, including repackaging.
- The project has no tests ("No tests to run"), so nothing was tested. The application was not started and the Oracle database is not available here, so Hibernate/OracleDialect start-up behaviour was not run here.
- check_target: all 5 compiled classes are Java 25.

## After the upgrade
- Spring Boot 3 / Spring Framework 6: a URL with a trailing slash no longer matches its controller mapping (404); check callers.
- Hibernate 6: Doctor names its own sequence (CNO_SEQ), so it is unaffected; check other id generation if added later.
- Remaining review: hard-coded datasource credentials and endpoints in application.properties were left as they are (not an upgrade need); externalise them.
- README.md still lists Java 1.8 in its table; update the documentation.
