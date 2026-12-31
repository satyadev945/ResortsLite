# M-BASIC: cloud readiness record

## Job
- Application: Java oracle test; component: Test Java oracle db test
- Stack: Java, Maven, Java 8 (Spring Boot 2.7.18); cloud: AWS; platform: linux

## Analysis summary
- rulesFound: 8; rules: 8; blockers: 17

## Rules
| ruleId | ruleName | category | severity | remediationName | remediationDesc |
|---|---|---|---|---|---|
| cr-java-0061 | Hard-coded File Paths | file-system-&-local-storage-dependencies | critical | Replace hard-coded file paths with Amazon S3 object storage | Replace file path-based read/write with Amazon S3 (AWS SDK for Java v2) |
| cr-java-0062 | Local File System Write Operations | file-system-&-local-storage-dependencies | critical | Replace local file writes with Amazon S3 for durable storage | Migrate local file writes to Amazon S3 |
| cr-java-0063 | Java.io.File Usage for Data Storage | file-system-&-local-storage-dependencies | critical | Migrate java.io.File operations to Amazon S3 using AWS SDK for Java v2 | Replace java.io.File storage with S3 client calls |
| cr-java-0065 | HTTP Session State Storage | state-management-&-session-issues | high | Replace HTTP session storage with Amazon ElastiCache for Redis | Spring Session on ElastiCache for Redis |
| cr-java-0067 | In-Memory Caching Without TTL | state-management-&-session-issues | medium | Replace in-memory caching with Amazon ElastiCache for Redis | Cache in ElastiCache for Redis with TTL |
| cr-java-0069 | Hard-coded Database Credentials | configuration-management | critical | Replace hard-coded database credentials with AWS Secrets Manager | Credentials from AWS Secrets Manager |
| cr-java-0077 | Hard-coded Ports | networking-&-communication | critical | Replace hard-coded ports with AWS Parameter Store and environment variable injection | Ports from configuration and environment variables |
| cr-java-0111 | Clock/Time Dependencies | configuration-management | high | Replace java.util.Date/Timer with java.time API and standardize on UTC across all services | java.time in UTC |

The remediationDetail text of each rule is in /.transform-job/input/analysis-report.json.

## Blockers
All 17 were fixed, none failed.
- blocker-1 (0061, ReportService.java:23), blocker-2 (0061, :37), blocker-3 (0061, :42): fixed
- blocker-4 (0062, ReportService.java:42): fixed
- blocker-5 (0063, :37), blocker-6 (0063, :39), blocker-7 (0063, :42): fixed
- blocker-8 (0069, BookingService.java:22), blocker-9 (0069, :23): fixed
- blocker-10 (0077, ReportService.java:28): fixed
- blocker-11 (0065, BookingController.java:6), blocker-12 (:27), blocker-13 (:34), blocker-14 (:35), blocker-15 (:48): fixed
- blocker-16 (0111, ReportService.java:70): fixed
- blocker-17 (0067, BookingController.java:19): fixed

## Transformation summary
blockerTypes 8, totalRulesProcessed 8, totalViolations 17, violationsResolved 17, violationsFailed 0, filesModified 6, successRate 100.
Description: reports go to S3, database credentials come from Secrets Manager, the port comes from PORT, time uses java.time in UTC, and sessions and the booking cache (with TTL) use ElastiCache for Redis.

## Changes made
- ReportService.java: the local report and backup paths became S3 key prefixes. The CSV is built in memory and written with S3 PutObject (APP_S3_BUCKET), with the client built lazily and SdkException handled like the old IOException. SERVER_PORT is read from PORT (default 8080). The timestamp uses DateTimeFormatter in UTC.
- BookingService.java: the DB_USER and DB_PASS literals are removed. dbUser() and dbPass() read the secret named by DB_SECRET_NAME lazily.
- BookingController.java: the static HashMap cache is now a Redis cache with a 3600 s TTL via StringRedisTemplate. The HttpSession code is unchanged by design; Spring Session stores it in Redis.
- application.properties: server.port=${PORT:8080}, spring.session.* and spring.redis.* bindings, and the AWS SDK loggers at WARN.
- pom.xml: AWS SDK BOM 2.61.10 (latest on Maven Central metadata in this job) with s3 and secretsmanager, spring-boot-starter-data-redis and spring-session-data-redis (versions managed by Spring Boot 2.7.18).

## Changes not made
None. The datasource username and password in application.properties are not named by a blocker and were left (see Deployment settings).

## Files changed
pom.xml, src/main/java/com/demo/resortslite/ReportService.java, src/main/java/com/demo/resortslite/BookingService.java, src/main/java/com/demo/resortslite/BookingController.java, src/main/resources/application.properties, M-BASIC.md

## Build and tests
- mvn -B -U clean test-compile: compiles. mvn -B -fae verify: BUILD SUCCESS, "No tests to run" (the project has no tests).
- Not run here: S3, Secrets Manager and Redis calls, and the application itself (no AWS account, Redis or Oracle database here).

## Deployment settings
- Cloud AWS, platform linux.
- Environment variables: APP_S3_BUCKET (no default); DB_SECRET_NAME (no default; secret JSON with username and password); PORT (default 8080); ELASTICACHE_ENDPOINT (default localhost); ELASTICACHE_PORT (default 6379); REDIS_PASSWORD (default empty); REDIS_SSL_ENABLED (default false); AWS_REGION and the SDK's default credential chain.
- IAM prerequisites: s3:PutObject on the bucket; secretsmanager:GetSecretValue (and kms:Decrypt) on the DB secret; network access to the ElastiCache endpoint.
- Leftover secrets (not named by any blocker, left unchanged): src/main/resources/application.properties line 30 (spring.datasource.username) and line 31 (spring.datasource.password).
- Other values left unchanged: the hosts and URLs in application.properties, DB_HOST in BookingService.java, and the http URLs in the Java files.

## After cloud readiness
- Move the datasource credentials in application.properties to Secrets Manager. The DB_SECRET_NAME reader in BookingService is ready, but nothing uses it yet because the old constants were unused.
- Create the S3 bucket and the ElastiCache cluster.
- A request that uses a session now fails if Redis is unreachable. This is how Spring Session works.
