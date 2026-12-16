package com.demo.resortslite;

import org.springframework.stereotype.Service;

import com.azure.core.exception.AzureException;
import com.azure.identity.DefaultAzureCredentialBuilder;
import com.azure.storage.blob.BlobContainerClient;
import com.azure.storage.blob.BlobServiceClient;
import com.azure.storage.blob.BlobServiceClientBuilder;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Date;
// Contenido binario: se almacena como BYTEA en PostgreSQL (getBytes()/setBytes(), sin IMAGE)
import java.util.HashMap;
import java.util.Map;

@Service
public class ReportService {

    // VIOLATION czr-java-001 [Software Portability / Mandatory]: Hardcoded absolute path.
    // /var/legacy/reports does not exist in a Docker container image. Breaks containerisation.
    // Must use volume mounts, cloud object storage (S3 / Azure Blob), or environment variable.
    private static final String REPORT_BASE_PATH = "/var/legacy/reports/"; // czr-java-001

    // VIOLATION czr-java-001 [Software Portability / Mandatory]: Windows-style absolute path
    // will fail on any Linux-based container or cloud host. Hard dependency on OS path structure.
    private static final String BACKUP_PATH = "C:\\ResortBackups\\nightly\\"; // czr-java-001

    // VIOLATION [Software Portability / High]: Fixed server port hardcoded in application logic.
    // Container orchestration (ECS / EKS) dynamically assigns ports. Hardcoded ports prevent
    // dynamic port binding required for modern container deployment and service discovery.
    private static final int SERVER_PORT = 8080; // czr-port-001

    // Cliente de Blob Storage: se crea una sola vez, en el primer uso y dentro del try de quien lo llama.
    private volatile BlobContainerClient containerClient;

    private BlobContainerClient getContainerClient() throws IOException {
        BlobContainerClient client = containerClient;
        if (client == null) {
            synchronized (this) {
                client = containerClient;
                if (client == null) {
                    String endpoint = System.getenv("AZURE_STORAGE_ENDPOINT");
                    String containerName = System.getenv("AZURE_STORAGE_CONTAINER");
                    if (endpoint == null || endpoint.isEmpty()) {
                        throw new IOException("AZURE_STORAGE_ENDPOINT is not set");
                    }
                    if (containerName == null || containerName.isEmpty()) {
                        throw new IOException("AZURE_STORAGE_CONTAINER is not set");
                    }
                    BlobServiceClient serviceClient = new BlobServiceClientBuilder()
                            .endpoint(endpoint)
                            .credential(new DefaultAzureCredentialBuilder().build())
                            .buildClient();
                    client = serviceClient.getBlobContainerClient(containerName);
                    if (!client.exists()) {
                        client.create();
                    }
                    containerClient = client;
                }
            }
        }
        return client;
    }

    public Map<String, Object> generateMonthlyReport(String month, String year) {
        String fileName = "resort_report_" + month + "_" + year + ".csv";
        String fullPath = REPORT_BASE_PATH + fileName; // czr-java-001

        Map<String, Object> result = new HashMap<>();

        try {
            // Los bytes del informe se construyen en memoria y van solo a Azure Blob Storage.
            StringBuilder content = new StringBuilder();
            content.append("BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n");
            content.append("BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n");
            content.append("BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n");
            byte[] data = content.toString().getBytes(StandardCharsets.UTF_8);

            BlobContainerClient container = getContainerClient();
            container.getBlobClient(fileName)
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
        String timestamp = new SimpleDateFormat("yyyy-MM-dd HH:mm:ss").format(new Date());
        Map<String, Object> info = new HashMap<>();
        info.put("reportPath", REPORT_BASE_PATH);  // czr-java-001
        info.put("backupPath", BACKUP_PATH);        // czr-java-001
        info.put("serverPort", SERVER_PORT);        // czr-port-001
        info.put("generatedAt", timestamp);
        return info;
    }
}
