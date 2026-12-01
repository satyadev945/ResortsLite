package com.demo.resortslite;

import com.azure.messaging.servicebus.ServiceBusClientBuilder;
import com.azure.messaging.servicebus.ServiceBusSenderClient;
import com.azure.messaging.servicebus.ServiceBusMessage;
import com.azure.storage.blob.BlobClient;
import com.azure.storage.blob.BlobContainerClient;
import com.azure.storage.blob.BlobServiceClient;
import com.azure.storage.blob.BlobServiceClientBuilder;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.io.ByteArrayInputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
// PostgreSQL: binary content is stored as BYTEA and accessed via getBytes()/setBytes() (no SQL Server IMAGE type).
import java.util.HashMap;
import java.util.Map;

/**
 * ReportService — generates and stores resort reports.
 *
 * cr-java-0063 FIX: All java.io.File / FileWriter persistent storage operations have been
 * replaced with Azure Blob Storage (azure-storage-blob SDK) to ensure data durability,
 * scalability, and cloud-native compliance.  The original violations were:
 *   - Line 37 (original): new File(REPORT_BASE_PATH)   → BlobContainerClient.exists() / create()
 *   - Line 39 (original): reportDir.mkdirs()           → containerClient.create()
 *   - Line 42 (original): new FileWriter(fullPath)     → blobClient.upload(inputStream, length, overwrite)
 *
 * cr-java-0111 FIX: Replaced server-local timezone-dependent java.util.Date /
 * SimpleDateFormat usage with timezone-agnostic java.time.OffsetDateTime (UTC) and
 * migrated scheduled task triggering to Azure Service Bus Scheduled Messages so that
 * time-sensitive operations are distributed, timezone-agnostic, and cloud-native.
 */
@Service
public class ReportService {

    // cr-java-0063 FIX: Replaced hardcoded absolute path "/var/legacy/reports/" with
    // Azure Blob Storage connection string injected via environment variable.
    @Value("${azure.storage.connection-string:${AZURE_STORAGE_CONNECTION_STRING:}}")
    private String azureStorageConnectionString;

    // cr-java-0063 FIX: Replaced hardcoded absolute path with environment-variable-driven
    // Azure Blob Storage container name (defaults to "reports" if not set).
    @Value("${azure.storage.container-name:${AZURE_STORAGE_CONTAINER_NAME:reports}}")
    private String containerName;

    // cr-java-0063 FIX: Removed hardcoded Windows-style backup path "C:\\ResortBackups\\nightly\\"
    // and replaced with Azure Blob Storage container name for backup blobs.
    @Value("${azure.storage.backup-container-name:${AZURE_STORAGE_BACKUP_CONTAINER_NAME:resort-backups}}")
    private String backupContainerName;

    // Fixed port: replaced hardcoded SERVER_PORT constant with environment-variable-driven value.
    @Value("${server.port:${SERVER_PORT:8080}}")
    private int serverPort;

    // cr-java-0111 FIX: Azure Service Bus connection string and queue name injected via
    // environment variables for distributed, timezone-agnostic scheduled task delivery.
    @Value("${azure.servicebus.connection-string:${AZURE_SERVICEBUS_CONNECTION_STRING:}}")
    private String serviceBusConnectionString;

    @Value("${azure.servicebus.queue-name:${AZURE_SERVICEBUS_QUEUE_NAME:report-schedule-queue}}")
    private String serviceBusQueueName;

    /**
     * Generates a monthly report and uploads it to Azure Blob Storage.
     *
     * cr-java-0063 FIX (Lines 37, 39, 42 of original source):
     *   - Removed: {@code File reportDir = new File(REPORT_BASE_PATH)} (line 37)
     *   - Removed: {@code reportDir.mkdirs()} (line 39)
     *   - Removed: {@code new FileWriter(fullPath)} (line 42)
     *   - Replaced with: Azure Blob Storage container creation check and BlobClient.upload()
     *     so that report data is stored durably in Azure Blob Storage instead of the local
     *     file system, which is ephemeral and unavailable in cloud/container environments.
     *
     * @param month the month for the report
     * @param year  the year for the report
     * @return a map containing the operation status and blob URL
     */
    public Map<String, Object> generateMonthlyReport(String month, String year) {
        // cr-java-0063 FIX: Blob name replaces the local file path constructed from
        // REPORT_BASE_PATH + fileName in the original code.
        String blobName = "resort_report_" + month + "_" + year + ".csv";

        Map<String, Object> result = new HashMap<>();

        try {
            // Build CSV content in memory (same data as original FileWriter writes).
            String csvContent = "BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n"
                    + "BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n"
                    + "BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n";

            byte[] contentBytes = csvContent.getBytes(StandardCharsets.UTF_8);
            InputStream dataStream = new ByteArrayInputStream(contentBytes);

            // cr-java-0063 FIX (Line 37 original — new File(REPORT_BASE_PATH)):
            // Obtain a BlobContainerClient for the target container instead of
            // constructing a java.io.File object pointing to a local directory.
            BlobServiceClient blobServiceClient = new BlobServiceClientBuilder()
                    .connectionString(azureStorageConnectionString)
                    .buildClient();

            BlobContainerClient containerClient = blobServiceClient.getBlobContainerClient(containerName);

            // cr-java-0063 FIX (Line 39 original — reportDir.mkdirs()):
            // Create the Azure Blob Storage container if it does not already exist,
            // replacing the local directory creation via File.mkdirs().
            if (!containerClient.exists()) {
                containerClient.create();
            }

            // cr-java-0063 FIX (Line 42 original — new FileWriter(fullPath)):
            // Upload the report content as a blob instead of writing to a local file
            // via FileWriter.  The overwrite flag (true) mirrors FileWriter's default
            // behaviour of overwriting an existing file at the same path.
            BlobClient blobClient = containerClient.getBlobClient(blobName);
            blobClient.upload(dataStream, contentBytes.length, true);

            result.put("status", "generated");
            result.put("path", blobClient.getBlobUrl());
            result.put("serverPort", serverPort);

        } catch (Exception e) {
            result.put("status", "error");
            result.put("message", e.getMessage());
        }

        return result;
    }

    /**
     * Builds the report download URL for a given report name.
     *
     * @param reportName the name of the report blob
     * @return the HTTPS URL to download the report from Azure Blob Storage
     */
    public String buildReportDownloadUrl(String reportName) {
        // cr-java-0088 FIX: Replaced plain HTTP hardcoded URL with Azure Blob Storage HTTPS URL.
        BlobServiceClient blobServiceClient = new BlobServiceClientBuilder()
                .connectionString(azureStorageConnectionString)
                .buildClient();
        BlobContainerClient containerClient = blobServiceClient.getBlobContainerClient(containerName);
        BlobClient blobClient = containerClient.getBlobClient(reportName);
        return blobClient.getBlobUrl();
    }

    /**
     * Returns system information including Azure Blob Storage container references.
     *
     * cr-java-0063 FIX: Replaced REPORT_BASE_PATH ("/var/legacy/reports/") and
     * BACKUP_PATH ("C:\\ResortBackups\\nightly\\") constants — which held hardcoded
     * local file system paths — with Azure Blob Storage container name references
     * sourced from environment variables.
     *
     * cr-java-0111 FIX (Line 70 of original source):
     *   - Removed: {@code new SimpleDateFormat("yyyy-MM-dd HH:mm:ss").format(new Date())}
     *     which relied on the server-local JVM timezone and system clock — both of which
     *     are non-deterministic across distributed cloud nodes and container restarts.
     *   - Replaced with: {@code OffsetDateTime.now(ZoneOffset.UTC)} formatted with an
     *     explicit ISO-8601 UTC formatter, ensuring timezone-agnostic, consistent
     *     timestamps regardless of the host node's locale or timezone setting.
     *   - Scheduled task triggering has been migrated to
     *     {@link #scheduleReportGeneration(String, String, long)} which uses Azure Service
     *     Bus Scheduled Messages for distributed, timezone-agnostic task delivery.
     *
     * @return a map containing storage container names and server metadata
     */
    public Map<String, Object> getSystemInfo() {
        // cr-java-0111 FIX: Replaced server-local timezone-dependent
        //   new SimpleDateFormat("yyyy-MM-dd HH:mm:ss").format(new Date())
        // with an explicit UTC OffsetDateTime formatted via DateTimeFormatter.
        // This ensures consistent, timezone-agnostic timestamps across all cloud
        // nodes and container instances regardless of the host's locale/timezone.
        String timestamp = OffsetDateTime.now(ZoneOffset.UTC)
                .format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss"));

        Map<String, Object> info = new HashMap<>();
        // cr-java-0063 FIX: reportPath / backupPath (local FS) → containerName / backupContainerName (Azure Blob)
        info.put("reportContainer", containerName);
        info.put("backupContainer", backupContainerName);
        info.put("serverPort", serverPort);
        info.put("generatedAt", timestamp);
        return info;
    }

    /**
     * Schedules a report generation task using Azure Service Bus Scheduled Messages.
     *
     * cr-java-0111 FIX: Replaces any java.util.Timer / TimerTask or server-local
     * scheduling approach with Azure Service Bus scheduled message delivery.
     * The message is enqueued with a future {@code scheduledEnqueueTime} expressed in
     * UTC ({@link ZoneOffset#UTC}), so the scheduling is timezone-agnostic and works
     * correctly across multi-region deployments and container restarts.
     *
     * <p>Usage example — schedule a report for 5 minutes from now:
     * <pre>
     *   reportService.scheduleReportGeneration("03", "2024", 5 * 60 * 1000L);
     * </pre>
     *
     * @param month          the report month (e.g. "03")
     * @param year           the report year (e.g. "2024")
     * @param delayMillis    delay in milliseconds from now (UTC) before the message
     *                       becomes available for processing
     */
    public void scheduleReportGeneration(String month, String year, long delayMillis) {
        // cr-java-0111 FIX: Build the scheduled enqueue time in explicit UTC to avoid
        // any server-local timezone dependency.
        OffsetDateTime scheduledEnqueueTime = OffsetDateTime.now(ZoneOffset.UTC)
                .plusNanos(delayMillis * 1_000_000L);

        String messageBody = String.format(
                "{\"action\":\"generateReport\",\"month\":\"%s\",\"year\":\"%s\"}", month, year);

        // cr-java-0111 FIX: Use Azure Service Bus SenderClient to enqueue a scheduled
        // message instead of relying on java.util.Timer which is bound to the local JVM
        // and fails in distributed / multi-instance cloud deployments.
        try (ServiceBusSenderClient senderClient = new ServiceBusClientBuilder()
                .connectionString(serviceBusConnectionString)
                .sender()
                .queueName(serviceBusQueueName)
                .buildClient()) {

            ServiceBusMessage message = new ServiceBusMessage(messageBody);
            message.setScheduledEnqueueTime(scheduledEnqueueTime);
            senderClient.sendMessage(message);
        }
    }
}
