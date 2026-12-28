# M-BASIC: Test Java mssql new

## Job
Application Test Java mssql new, component Test Java mssql new, stack Java, build tool Maven, Java 8, cloud Azure, platform linux.

## Analysis summary
rulesFound: 8 rules, 17 blockers.

## Rules
| ruleId | ruleName | category | severity | remediationName | remediationDesc |
|---|---|---|---|---|---|
| cr-java-0061 | Hard-coded File Paths | file-system-&-local-storage-dependencies | critical | Replace hard-coded file paths with Azure Blob Storage | Replace file path operations with Azure Blob Storage using the Azure SDK for Java |
| cr-java-0062 | Local File System Write Operations | file-system-&-local-storage-dependencies | critical | Replace local file writes with Azure Blob Storage for persistent data | Migrate local file writes to Azure Blob Storage |
| cr-java-0063 | Java.io.File Usage for Data Storage | file-system-&-local-storage-dependencies | critical | Migrate java.io.File operations to Azure Blob Storage | Replace java.io.File persistent storage with Azure Blob Storage |
| cr-java-0065 | HTTP Session State Storage | state-management-&-session-issues | high | Externalize session state to Azure Cache for Redis | Replace in-memory HTTP session storage with Azure Cache for Redis |
| cr-java-0067 | In-Memory Caching Without TTL | state-management-&-session-issues | medium | Replace in-memory cache with Azure Cache for Redis | Migrate in-memory caches to Azure Cache for Redis with TTL |
| cr-java-0069 | Hard-coded Database Credentials | configuration-management | critical | Migrate hard-coded credentials to Azure Key Vault | Replace hard-coded DB credentials with Azure Key Vault and DefaultAzureCredential |
| cr-java-0077 | Hard-coded Ports | networking-&-communication | critical | Replace hard-coded ports with Azure App Configuration and environment variables | Externalize port numbers to configuration and environment variables |
| cr-java-0111 | Clock/Time Dependencies | configuration-management | high | Replace local timers with Azure Service Bus Scheduled Messages | Remove server-local clock and timer dependencies (here a local-time SimpleDateFormat, replaced by java.time in UTC) |

The full remediationDetail text of each rule is in the analysis report (/.transform-job/input/analysis-report.json).

## Blockers
All 17 fixed.
- blocker-1, 2, 3 (cr-java-0061), ReportService.java lines 23, 37, 42: fixed
- blocker-4 (cr-java-0062), ReportService.java line 42: fixed
- blocker-5, 6, 7 (cr-java-0063), ReportService.java lines 37, 39, 42: fixed
- blocker-8, 9 (cr-java-0069), BookingService.java lines 22, 23: fixed
- blocker-10 (cr-java-0077), ReportService.java line 28: fixed
- blocker-11 to 15 (cr-java-0065), BookingController.java lines 6, 27, 34, 35, 48: fixed
- blocker-16 (cr-java-0111), ReportService.java line 70: fixed
- blocker-17 (cr-java-0067), BookingController.java line 19: fixed

## Transformation summary
blockerTypes 8, totalRulesProcessed 8, totalViolations 17, violationsResolved 17, violationsFailed 0, filesModified 6, successRate 100.
Description: report files go to Azure Blob Storage, DB credential constants replaced by Key Vault reads, session and booking cache moved to Azure Cache for Redis (15 minute TTL), port from PORT (default 8080), SimpleDateFormat replaced by java.time in UTC.

## Changes made
- ReportService.java: file writes replaced by a Blob Storage upload (blockers 1-7); port read from server.port (blocker 10); java.time in UTC (blocker 16). Path constants are now blob prefixes (reports/, ResortBackups/nightly/); a failure goes to the old catch (status error).
- BookingService.java: the DB_USER and DB_PASS literals removed; user from DB_USER, password from Key Vault (blockers 8, 9).
- BookingController.java: session kept through Spring Session on Redis (blockers 11-15); static HashMap replaced by Redis with a 15 minute TTL, best-effort (blocker 17).
- pom.xml: azure-sdk-bom 1.3.10 (newest release in the Maven Central lookup), azure-storage-blob, azure-identity, azure-security-keyvault-secrets, spring-boot-starter-data-redis, spring-session-data-redis.
- application.properties: PORT, storage, Redis and session keys, SDK loggers at WARN.

## Changes not made
None.

## Files changed
pom.xml, src/main/java/com/demo/resortslite/ReportService.java, src/main/java/com/demo/resortslite/BookingService.java, src/main/java/com/demo/resortslite/BookingController.java, src/main/resources/application.properties, M-BASIC.md

## Build and tests
mvn clean test-compile and mvn verify succeed. The project has no tests. Not run here: the application, Azure Blob Storage, Key Vault, Redis and the SQL Server database.

## Deployment settings
Cloud Azure, platform linux. New settings:
- PORT (default 8080)
- AZURE_STORAGE_ENDPOINT and AZURE_STORAGE_CONTAINER (no default; unset gives status error from the report method, as a failed write did)
- AZURE_REDIS_HOST (default localhost), AZURE_REDIS_PORT (default 6380), AZURE_REDIS_KEY
- KEY_VAULT_URL, DB_PASSWORD_SECRET (Key Vault secret name), DB_USER
Prerequisites: a managed identity (or the DefaultAzureCredential chain) with Storage Blob Data Contributor on the storage account and secret get permission on the Key Vault; an Azure Cache for Redis instance on the SSL port.
Leftover secrets (not changed, values not shown): src/main/resources/application.properties, spring.datasource.password (about line 25) and spring.datasource.username.
Note: the datasource itself (spring.datasource.*) still reads its password from application.properties; BookingService's Key Vault accessors replace only the flagged constants.

## After cloud readiness
Move spring.datasource.password to Key Vault; create the blob container; check that the Redis session works over SSL; the report timestamp in getSystemInfo is now UTC.
