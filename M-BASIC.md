# M-BASIC.md — Cloud Readiness Record (Agentic flow e2e / testing agentic e2 check)

## Job
Application Agentic flow e2e, component testing agentic e2 check, stack Java, build tool Maven, Java 8, cloud Azure, platform linux.

## Analysis summary
Rules found: 8 (rulesFound = 8). Blockers: 17.

## Rules
| ruleId | ruleName | category | severity | remediationName |
|---|---|---|---|---|
| cr-java-0061 | Hard-coded File Paths | file-system-&-local-storage-dependencies | critical | Replace hard-coded file paths with Azure Blob Storage |
| cr-java-0062 | Local File System Write Operations | file-system-&-local-storage-dependencies | critical | Replace local file writes with Azure Blob Storage for persistent data |
| cr-java-0063 | Java.io.File Usage for Data Storage | file-system-&-local-storage-dependencies | critical | Migrate java.io.File operations to Azure Blob Storage |
| cr-java-0065 | HTTP Session State Storage | state-management-&-session-issues | high | Externalize session state to Azure Cache for Redis |
| cr-java-0067 | In-Memory Caching Without TTL | state-management-&-session-issues | medium | Replace in-memory cache with Azure Cache for Redis |
| cr-java-0069 | Hard-coded Database Credentials | configuration-management | critical | Migrate hard-coded credentials to Azure Key Vault |
| cr-java-0077 | Hard-coded Ports | networking-&-communication | critical | Replace hard-coded ports with Azure App Configuration and environment variables |
| cr-java-0111 | Clock/Time Dependencies | configuration-management | high | Replace local timers with Azure Service Bus Scheduled Messages |

Rules' remediationDesc / remediationDetail (see analysis-report.json for the full text):
- cr-java-0061/0062/0063: replace all file-path/File/FileWriter operations in the app with Azure Blob Storage (com.azure:azure-storage-blob + azure-identity, DefaultAzureCredential, Managed Identity). Endpoint and container are configuration keys read from the environment (AZURE_STORAGE_ENDPOINT, AZURE_STORAGE_CONTAINER).
- cr-java-0065: store session state in Azure Cache for Redis (Spring Session + spring.session.store-type=redis, host/SSL port 6380/password bound from the environment).
- cr-java-0067: replace the in-memory HashMap cache with a Redis-backed cache with a TTL (15 min).
- cr-java-0069: remove hard-coded database credentials from source (Azure Key Vault references, DefaultAzureCredential).
- cr-java-0077: read ports from configuration/environment (server.port=${PORT:<old>} for the listen port; other ports read where the literal was, keeping the old default).
- cr-java-0111: never parse/format with server-local SimpleDateFormat/Date; use java.time with ZoneOffset.UTC. (The flagged line is a format, not a timer.)

## Blockers
| id | ruleId | filePath | begin-end | status |
|---|---|---|---|---|
| blocker-1 | cr-java-0061 | src/main/java/com/demo/resortslite/ReportService.java | 23-23 | fixed |
| blocker-2 | cr-java-0061 | src/main/java/com/demo/resortslite/ReportService.java | 37-37 | fixed |
| blocker-3 | cr-java-0061 | src/main/java/com/demo/resortslite/ReportService.java | 42-42 | fixed |
| blocker-4 | cr-java-0062 | src/main/java/com/demo/resortslite/ReportService.java | 42-42 | fixed |
| blocker-5 | cr-java-0063 | src/main/java/com/demo/resortslite/ReportService.java | 37-37 | fixed |
| blocker-6 | cr-java-0063 | src/main/java/com/demo/resortslite/ReportService.java | 39-39 | fixed |
| blocker-7 | cr-java-0063 | src/main/java/com/demo/resortslite/ReportService.java | 42-42 | fixed |
| blocker-8 | cr-java-0069 | src/main/java/com/demo/resortslite/BookingService.java | 22-22 | fixed |
| blocker-9 | cr-java-0069 | src/main/java/com/demo/resortslite/BookingService.java | 23-23 | fixed |
| blocker-10 | cr-java-0077 | src/main/java/com/demo/resortslite/ReportService.java | 28-28 | fixed |
| blocker-11 | cr-java-0065 | src/main/java/com/demo/resortslite/BookingController.java | 6-6 | fixed |
| blocker-12 | cr-java-0065 | src/main/java/com/demo/resortslite/BookingController.java | 27-27 | fixed |
| blocker-13 | cr-java-0065 | src/main/java/com/demo/resortslite/BookingController.java | 34-34 | fixed |
| blocker-14 | cr-java-0065 | src/main/java/com/demo/resortslite/BookingController.java | 35-35 | fixed |
| blocker-15 | cr-java-0065 | src/main/java/com/demo/resortslite/BookingController.java | 48-48 | fixed |
| blocker-16 | cr-java-0111 | src/main/java/com/demo/resortslite/ReportService.java | 70-70 | fixed |
| blocker-17 | cr-java-0067 | src/main/java/com/demo/resortslite/BookingController.java | 19-19 | fixed |

## Transformation summary
- blockerTypes: 8 — totalRulesProcessed: 8 — totalViolations: 17 — violationsResolved: 17 — violationsFailed: 0 — filesModified: 6 — successRate: 100
- Per-rule: cr-java-0061 3/3, cr-java-0062 1/1, cr-java-0063 3/3, cr-java-0069 2/2, cr-java-0077 1/1, cr-java-0065 5/5, cr-java-0067 1/1, cr-java-0111 1/1.
- description: Java 8 — local file paths/writes moved to lazy Azure Blob Storage uploads, ports externalized, UTC timestamps, session state and the booking cache externalized to Azure Cache for Redis, and the two hard-coded credential literals removed.

## Changes made
1. src/main/java/com/demo/resortslite/ReportService.java — File/FileWriter/paths removed; lazy BlobServiceClient built inside the old try (throwing IOException when AZURE_STORAGE_ENDPOINT/AZURE_STORAGE_CONTAINER is unset); report CSV uploaded to the container; result "path" = blob URL; SERVER_PORT read from SERVER_PORT env (default 8080); getSystemInfo "reportPath"/"backupPath" = AZURE_STORAGE_CONTAINER/AZURE_BACKUP_CONTAINER; timestamp formatted with DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss") in ZoneOffset.UTC.
2. src/main/java/com/demo/resortslite/BookingService.java — removed the unused DB_USER/DB_PASS literals (nothing consumed them; credentials keep flowing via spring.datasource.*).
3. src/main/java/com/demo/resortslite/BookingController.java — bookingCache HashMap replaced by RedisTemplate<String, Object> with a 15-minute TTL; HttpSession API kept (session state now externalized via Spring Session).
4. src/main/resources/application.properties — added spring.session.store-type=redis, spring.redis.host/port/password/ssl bound from AZURE_REDIS_HOST/PORT/KEY (defaults localhost:6380, SSL on), and logging.level.com.azure=WARN.
5. pom.xml — added com.azure:azure-sdk-bom:1.3.10 (dependencyManagement import), azure-storage-blob + azure-identity (BOM-managed, Java 8 bytecode), spring-boot-starter-data-redis + spring-session-data-redis (parent-managed).

## Changes not made
None. (No blocker failed.)

## Files changed
- pom.xml
- src/main/java/com/demo/resortslite/ReportService.java
- src/main/java/com/demo/resortslite/BookingService.java
- src/main/java/com/demo/resortslite/BookingController.java
- src/main/resources/application.properties
- /M-BASIC.md

## Build and tests
- mvn -B -U clean test-compile → BUILD SUCCESS (Maven 3.8.4, Java 8/Temurin 1.8.0_504). Final confirmation via the compile_code tool: "The code compiles" (main + test code, BUILD SUCCESS).
- mvn -B -fae verify → BUILD SUCCESS ("No tests to run" — the project contains no test sources).
- Nothing was not compiled or tested; the project has no tests to run and no test database of its own (it uses H2/SQL Server at runtime, untouched).
- Note: AZURE_STORAGE_ENDPOINT/AZURE_STORAGE_CONTAINER/AZURE_REDIS_HOST are unset in this environment, so the app cannot exercise the new Azure paths here — that is by design (lazy clients, app still starts).

## Deployment settings
- Cloud/platform: Azure, linux.
- Environment variables introduced: AZURE_STORAGE_ENDPOINT (blob endpoint, no default), AZURE_STORAGE_CONTAINER (reports container, no default), AZURE_BACKUP_CONTAINER (backup container, no default), SERVER_PORT (default 8080), AZURE_REDIS_HOST (default localhost), AZURE_REDIS_PORT (default 6380), AZURE_REDIS_KEY (no default).
- Configuration keys added to application.properties: spring.session.store-type/redis host/port/password/ssl, logging.level.com.azure=WARN.
- Secret-store names introduced: none (the two credential literals were unused and were deleted; no Key Vault read is made). The app's real credential flow is the pre-existing spring.datasource.* (un-ticked cr-java-0021) and is unchanged.
- IAM / runtime prerequisites: app identity with "Storage Blob Data Contributor" on the storage account (containers: reports + backups); app identity with Azure Cache for Redis Data Access; outbound 443 access to the storage and Redis endpoints.

Leftover plaintext secret (not a ticked rule, left as-is): application.properties line 12 (spring.datasource.password) and Spring datasource credentials in the same file — flagged in the report description, never repeated here.

## After cloud readiness
- Provision Azure Storage account + containers (reports, backups) and set AZURE_STORAGE_ENDPOINT/AZURE_STORAGE_CONTAINER/AZURE_BACKUP_CONTAINER.
- Provision Azure Cache for Redis (SSL, port 6380, non-SSL port disabled) and set AZURE_REDIS_HOST/AZURE_REDIS_KEY; note the app now fails requests (not boots) if Redis is unreachable, by design of the session-externalization remediation.
- Review and migrate the remaining un-ticked cr-java-0021/czr-port-001/0088/sql-inject/sec-weak-hash patterns (application.properties datasource literals, internal service endpoints, /var/legacy/reports/ path in BookingController, MD5 hashing, SQL string concatenation) in a later pass.
