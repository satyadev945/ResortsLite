package com.demo.resortslite;

import com.azure.core.exception.AzureException;
import com.azure.identity.DefaultAzureCredentialBuilder;
import com.azure.storage.blob.BlobContainerClient;
import com.azure.storage.blob.BlobServiceClientBuilder;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.HashMap;
import java.util.Map;

@Service
public class ReportService {

    // Reports are kept in Azure Blob Storage: the old directory is now the blob name prefix
    // inside the container named by AZURE_STORAGE_CONTAINER.
    private static final String REPORT_BASE_PATH = "reports/"; // czr-java-001

    // The old Windows backup folder is now a blob name prefix in the same container.
    private static final String BACKUP_PATH = "ResortBackups/nightly/"; // czr-java-001

    // Port the application listens on: server.port=${PORT:8080} in application.properties.
    @Value("${server.port:8080}")
    private int serverPort; // czr-port-001

    // Blob Storage account endpoint and container, set through AZURE_STORAGE_ENDPOINT and
    // AZURE_STORAGE_CONTAINER (azure.storage.endpoint / azure.storage.container).
    @Value("${azure.storage.endpoint:}")
    private String storageEndpoint;

    @Value("${azure.storage.container:}")
    private String storageContainer;

    // Report payloads are stored as PostgreSQL BYTEA (replaces SQL Server IMAGE); access them
    // with standard JDBC getBytes()/setBytes().
    private static final String REPORT_PAYLOAD_COLUMN_TYPE = "BYTEA";

    // Built lazily on first use, inside the old try of generateMonthlyReport.
    private BlobContainerClient containerClient;

    private synchronized BlobContainerClient getContainerClient() throws IOException {
        if (containerClient == null) {
            if (storageEndpoint == null || storageEndpoint.trim().isEmpty()) {
                throw new IOException("AZURE_STORAGE_ENDPOINT is not set");
            }
            if (storageContainer == null || storageContainer.trim().isEmpty()) {
                throw new IOException("AZURE_STORAGE_CONTAINER is not set");
            }
            containerClient = new BlobServiceClientBuilder()
                    .endpoint(storageEndpoint)
                    .credential(new DefaultAzureCredentialBuilder().build())
                    .buildClient()
                    .getBlobContainerClient(storageContainer);
        }
        return containerClient;
    }

    public Map<String, Object> generateMonthlyReport(String month, String year) {
        String fileName = "resort_report_" + month + "_" + year + ".csv";
        String fullPath = REPORT_BASE_PATH + fileName; // blob name

        Map<String, Object> result = new HashMap<>();

        try {
            StringBuilder content = new StringBuilder();
            content.append("BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n");
            content.append("BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n");
            content.append("BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n");
            byte[] data = content.toString().getBytes(StandardCharsets.UTF_8);

            getContainerClient()
                    .getBlobClient(fullPath)
                    .upload(new ByteArrayInputStream(data), data.length, true);

            result.put("status", "generated");
            result.put("path", fullPath);
            result.put("serverPort", serverPort); // czr-port-001

        } catch (IOException | AzureException e) {
            result.put("status", "error");
            result.put("message", e.getMessage());
        }

        return result;
    }

    // VIOLATION [Code Sustainability / Medium]: No JavaDoc or method documentation.
    // Missing documentation is flagged across all public methods in the codebase.
    // This increases onboarding time and transformation risk for automated tools.
    public String buildReportDownloadUrl(String reportName) { // doc-missing-001
        // VIOLATION cr-java-0088 [Cloud Compatibility / Mandatory]: Plain HTTP URL
        // hardcoded for report download. Cloud security standards enforce HTTPS.
        return "http://reports.resorts-internal.com:8080/download/" + reportName; // cr-java-0088
    }

    public Map<String, Object> getSystemInfo() { // doc-missing-001
        String timestamp = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss")
                .withZone(ZoneOffset.UTC).format(Instant.now());
        Map<String, Object> info = new HashMap<>();
        info.put("reportPath", REPORT_BASE_PATH);  // czr-java-001
        info.put("backupPath", BACKUP_PATH);        // czr-java-001
        info.put("serverPort", serverPort);         // czr-port-001
        info.put("generatedAt", timestamp);
        return info;
    }
}
