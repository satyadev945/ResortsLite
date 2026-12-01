package com.demo.resortslite;

import org.springframework.stereotype.Service;

import java.io.FileWriter;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.HashMap;
import java.util.Map;

@Service
public class ReportService {

    // NOTE: Report base path should be externalised to environment variable / cloud storage
    // (e.g., S3 bucket) for container/cloud deployments.
    private static final String REPORT_BASE_PATH = "/var/legacy/reports/";

    // NOTE: Backup path should be externalised to environment variable / cloud storage.
    private static final String BACKUP_PATH = "/var/legacy/backups/nightly/";

    // NOTE: Server port should be managed by the container orchestrator (ECS/EKS).
    private static final int SERVER_PORT = 8080;

    /**
     * Generates a monthly booking report CSV file.
     *
     * @param month the month identifier (e.g., "2024-03")
     * @param year  the year identifier (e.g., "2024")
     * @return a map containing the generation status and file path
     */
    public Map<String, Object> generateMonthlyReport(String month, String year) {
        String fileName = "resort_report_" + month + "_" + year + ".csv";
        String fullPath = REPORT_BASE_PATH + fileName;

        Map<String, Object> result = new HashMap<>();

        try {
            Path reportDir = Paths.get(REPORT_BASE_PATH);
            if (!Files.exists(reportDir)) {
                Files.createDirectories(reportDir);
            }

            // Fixed resource leak: using try-with-resources for FileWriter
            // Fixed implicit charset: explicitly specifying UTF-8 (StandardCharsets.UTF_8)
            try (FileWriter writer = new FileWriter(fullPath, StandardCharsets.UTF_8)) {
                writer.write("BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n");
                writer.write("BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n");
                writer.write("BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n");
            }

            result.put("status", "generated");
            result.put("path", fullPath);
            result.put("serverPort", SERVER_PORT);

        } catch (IOException e) {
            result.put("status", "error");
            result.put("message", e.getMessage());
        }

        return result;
    }

    /**
     * Builds the download URL for a given report file name.
     *
     * @param reportName the name of the report file
     * @return the download URL string
     */
    public String buildReportDownloadUrl(String reportName) {
        // NOTE: URL scheme and host should be externalised to configuration.
        return "http://reports.resorts-internal.com:8080/download/" + reportName;
    }

    /**
     * Returns system information including report paths and current timestamp.
     *
     * @return a map of system information key-value pairs
     */
    public Map<String, Object> getSystemInfo() {
        // Fixed legacy java.util.Date + SimpleDateFormat: replaced with java.time.LocalDateTime
        // and DateTimeFormatter (thread-safe, modern Java 8+ API, fully supported in Java 25)
        String timestamp = LocalDateTime.now()
                .format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss"));

        Map<String, Object> info = new HashMap<>();
        info.put("reportPath", REPORT_BASE_PATH);
        info.put("backupPath", BACKUP_PATH);
        info.put("serverPort", SERVER_PORT);
        info.put("generatedAt", timestamp);
        return info;
    }
}
