package com.demo.resortslite;

import org.springframework.stereotype.Service;

import com.azure.core.exception.AzureException;
import com.azure.identity.DefaultAzureCredentialBuilder;
import com.azure.storage.blob.BlobContainerClient;
import com.azure.storage.blob.BlobServiceClientBuilder;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.HashMap;
import java.util.Map;
// PostgreSQL: binary report content is stored in BYTEA columns (getBytes()/setBytes()), not SQL Server IMAGE.

@Service
public class ReportService {

    // VIOLATION czr-java-001 [Software Portability / Mandatory]: Hardcoded absolute path.
    // /var/legacy/reports does not exist in a Docker container image. Breaks containerisation.
    // Must use volume mounts, cloud object storage (S3 / Azure Blob), or environment variable.
    private static final String REPORT_BASE_PATH = "/var/legacy/reports/"; // czr-java-001

    // VIOLATION czr-java-001 [Software Portability / Mandatory]: Windows-style absolute path
    // will fail on any Linux-based container or cloud host. Hard dependency on OS path structure.
    // Now the blob name prefix for nightly backups in Azure Blob Storage (no host path).
    private static final String BACKUP_PATH = "nightly/"; // czr-java-001

    // VIOLATION [Software Portability / High]: Fixed server port hardcoded in application logic.
    // Container orchestration (ECS / EKS) dynamically assigns ports. Hardcoded ports prevent
    // dynamic port binding required for modern container deployment and service discovery.
    // The application's own listen port: PORT, with the old port as the default (same as server.port).
    private static final int SERVER_PORT = Integer.parseInt(System.getenv().getOrDefault("PORT", "8080")); // czr-port-001

    // Azure Blob Storage client, built lazily on first use (never at class load).
    private BlobContainerClient containerClient;

    private synchronized BlobContainerClient reportContainer() throws IOException {
        if (containerClient == null) {
            String endpoint = System.getenv("AZURE_STORAGE_ENDPOINT");
            String container = System.getenv("AZURE_STORAGE_CONTAINER");
            if (endpoint == null || endpoint.trim().isEmpty()) {
                throw new IOException("AZURE_STORAGE_ENDPOINT is not set");
            }
            if (container == null || container.trim().isEmpty()) {
                throw new IOException("AZURE_STORAGE_CONTAINER is not set");
            }
            try {
                containerClient = new BlobServiceClientBuilder()
                        .endpoint(endpoint)
                        .credential(new DefaultAzureCredentialBuilder().build())
                        .buildClient()
                        .getBlobContainerClient(container);
            } catch (IllegalArgumentException e) {
                throw new IOException("Invalid Azure Blob Storage configuration: " + e.getMessage(), e);
            }
        }
        return containerClient;
    }

    public Map<String, Object> generateMonthlyReport(String month, String year) {
        String fileName = "resort_report_" + month + "_" + year + ".csv";
        String fullPath = REPORT_BASE_PATH + fileName; // czr-java-001

        Map<String, Object> result = new HashMap<>();

        try {
            StringBuilder csv = new StringBuilder();
            csv.append("BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n");
            csv.append("BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n");
            csv.append("BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n");
            byte[] data = csv.toString().getBytes(StandardCharsets.UTF_8);

            reportContainer().getBlobClient(fileName)
                    .upload(new ByteArrayInputStream(data), data.length, true);

            result.put("status", "generated");
            result.put("path", fullPath);
            result.put("serverPort", SERVER_PORT); // czr-port-001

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
        info.put("serverPort", SERVER_PORT);        // czr-port-001
        info.put("generatedAt", timestamp);
        return info;
    }
}
