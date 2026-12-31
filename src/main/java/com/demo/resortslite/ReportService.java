package com.demo.resortslite;

import org.springframework.stereotype.Service;

import com.azure.core.exception.AzureException;
import com.azure.identity.DefaultAzureCredentialBuilder;
import com.azure.storage.blob.BlobClient;
import com.azure.storage.blob.BlobContainerClient;
import com.azure.storage.blob.BlobServiceClient;
import com.azure.storage.blob.BlobServiceClientBuilder;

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

    // Fixed server port moved to configuration (cr-java-0077 / czr-port-001).
    // Reads SERVER_PORT from the environment; the previous value of 8080 is kept as the default.
    private static final int SERVER_PORT = Integer.parseInt(
            System.getenv().getOrDefault("SERVER_PORT", "8080"));

    private BlobServiceClient blobServiceClient;

    private BlobServiceClient getBlobServiceClient() throws IOException {
        if (blobServiceClient == null) {
            String endpoint = System.getenv("AZURE_STORAGE_ENDPOINT");
            if (endpoint == null || endpoint.trim().isEmpty()) {
                throw new IOException("AZURE_STORAGE_ENDPOINT is not set");
            }
            blobServiceClient = new BlobServiceClientBuilder()
                    .endpoint(endpoint)
                    .credential(new DefaultAzureCredentialBuilder().build())
                    .buildClient();
        }
        return blobServiceClient;
    }

    public Map<String, Object> generateMonthlyReport(String month, String year) {
        String fileName = "resort_report_" + month + "_" + year + ".csv";

        Map<String, Object> result = new HashMap<>();

        try {
            String container = System.getenv("AZURE_STORAGE_CONTAINER");
            if (container == null || container.trim().isEmpty()) {
                throw new IOException("AZURE_STORAGE_CONTAINER is not set");
            }

            BlobContainerClient containerClient = getBlobServiceClient().getBlobContainerClient(container);
            BlobClient blobClient = containerClient.getBlobClient(fileName);

            String content = "BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n"
                    + "BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n"
                    + "BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n";
            byte[] data = content.getBytes(StandardCharsets.UTF_8);
            blobClient.upload(new ByteArrayInputStream(data), data.length, true);

            result.put("status", "generated");
            result.put("path", blobClient.getBlobUrl());
            result.put("serverPort", SERVER_PORT);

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
        String timestamp = Instant.now()
                .atZone(ZoneOffset.UTC)
                .format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss"));
        Map<String, Object> info = new HashMap<>();
        info.put("reportPath", System.getenv("AZURE_STORAGE_CONTAINER"));
        info.put("backupPath", System.getenv("AZURE_BACKUP_CONTAINER"));
        info.put("serverPort", SERVER_PORT);
        info.put("generatedAt", timestamp);
        return info;
    }
}
