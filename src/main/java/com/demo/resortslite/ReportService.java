package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.io.File;
import java.io.FileWriter;
import java.io.IOException;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.HashMap;
import java.util.Map;

@Service
public class ReportService {

    // Binary report content is stored as PostgreSQL BYTEA (was SQL Server IMAGE); use byte[] with getBytes()/setBytes().
    // cz-java-0057: Replaced hardcoded absolute path "/var/legacy/reports/" with
    // environment-variable-backed @Value. Set REPORT_BASE_PATH env var in EKS ConfigMap/Pod spec.
    @Value("${app.report.base-path:${REPORT_BASE_PATH:/var/legacy/reports}}")
    private String reportBasePath; // cz-java-0057

    // cz-java-0057: Replaced hardcoded Windows absolute path "C:\\ResortBackups\\nightly\\"
    // with environment-variable-backed @Value. Set BACKUP_PATH env var in EKS ConfigMap/Pod spec.
    @Value("${app.backup.path:${BACKUP_PATH:/backups/nightly}}")
    private String backupPath; // cz-java-0057

    // cz-java-0061: Replaced hardcoded port 8080 with environment-variable-backed @Value.
    // Container orchestration (ECS / EKS) dynamically assigns ports; hardcoded ports prevent
    // dynamic port binding required for modern container deployment and service discovery.
    // Set SERVER_PORT env var in EKS ConfigMap/Pod spec (e.g. SERVER_PORT=8080).
    @Value("${server.port:${SERVER_PORT:8080}}")
    private int serverPort; // cz-java-0061

    public Map<String, Object> generateMonthlyReport(String month, String year) {
        String fileName = "resort_report_" + month + "_" + year + ".csv";
        String fullPath = reportBasePath + "/" + fileName; // cz-java-0057

        Map<String, Object> result = new HashMap<>();

        try {
            File reportDir = new File(reportBasePath); // cz-java-0057
            if (!reportDir.exists()) {
                reportDir.mkdirs();
            }

            FileWriter writer = new FileWriter(fullPath);
            writer.write("BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n");
            writer.write("BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n");
            writer.write("BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n");
            writer.close();

            result.put("status", "generated");
            result.put("path", fullPath);
            result.put("serverPort", serverPort); // cz-java-0061: now env-var-driven

        } catch (IOException e) {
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
        info.put("reportPath", reportBasePath);  // cz-java-0057
        info.put("backupPath", backupPath);       // cz-java-0057
        info.put("serverPort", serverPort);       // cz-java-0061: now env-var-driven
        info.put("generatedAt", timestamp);
        return info;
    }
}
