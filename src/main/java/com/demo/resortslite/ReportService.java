package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import software.amazon.awssdk.core.sync.RequestBody;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;

import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.HashMap;
import java.util.Map;
import org.springframework.beans.factory.annotation.Autowired;

@Service
public class ReportService {

    // cr-java-0061: Replaced hardcoded absolute path "/var/legacy/reports/" with Amazon S3 bucket
    // configured via environment variable AWS_S3_REPORTS_BUCKET.
    @Value("${aws.s3.reports.bucket:${AWS_S3_REPORTS_BUCKET:resort-reports-bucket}}")
    private String reportsBucket;

    // cr-java-0061: Replaced hardcoded Windows-style backup path "C:\\ResortBackups\\nightly\\"
    // with Amazon S3 bucket configured via environment variable AWS_S3_BACKUP_BUCKET.
    @Value("${aws.s3.backup.bucket:${AWS_S3_BACKUP_BUCKET:resort-backup-bucket}}")
    private String backupBucket;

    // cr-java-0077: Replaced hardcoded SERVER_PORT constant with AWS Parameter Store /
    // environment variable injection. The port is resolved at runtime from the SERVER_PORT
    // environment variable (injected by ECS task definition, EKS pod spec, or Elastic
    // Beanstalk environment properties). No hardcoded default port is embedded in source code.
    @Value("${server.port:${SERVER_PORT:}}")
    private int serverPort;

    private final S3Client s3Client;

    public ReportService(S3Client s3Client) {
        this.s3Client = s3Client;
    }

    public Map<String, Object> generateMonthlyReport(String month, String year) {
        // cr-java-0063 (line 37): Removed "new File(REPORT_BASE_PATH)" — java.io.File usage for
        // persistent data storage replaced with Amazon S3 object key construction. No local
        // filesystem directory object is created; S3 bucket serves as the durable storage target.
        String s3Key = "reports/resort_report_" + month + "_" + year + ".csv";

        Map<String, Object> result = new HashMap<>();

        try {
            // cr-java-0063 (line 39): Removed "reportDir.mkdirs()" — directory creation on the
            // local filesystem is not needed in cloud-native storage. Amazon S3 uses a flat
            // key-based namespace; no directory hierarchy needs to be pre-created.
            //
            // cr-java-0063 (line 42): Removed "new FileWriter(fullPath)" — writing to a local
            // file via java.io.FileWriter is replaced with an Amazon S3 PutObjectRequest.
            // Data is stored durably in S3 and survives container restarts and scaling events.
            String csvContent = "BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n"
                    + "BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n"
                    + "BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n";

            PutObjectRequest putRequest = PutObjectRequest.builder()
                    .bucket(reportsBucket)
                    .key(s3Key)
                    .contentType("text/csv")
                    .build();

            s3Client.putObject(putRequest, RequestBody.fromString(csvContent));

            String s3Url = "s3://" + reportsBucket + "/" + s3Key;
            result.put("status", "generated");
            result.put("path", s3Url);
            result.put("serverPort", serverPort);

        } catch (Exception e) {
            result.put("status", "error");
            result.put("message", e.getMessage());
        }

        return result;
    }

    public String buildReportDownloadUrl(String reportName) {
        // VIOLATION cr-java-0088 [Cloud Compatibility / Mandatory]: Plain HTTP URL
        // hardcoded for report download. Cloud security standards enforce HTTPS.
        return "http://reports.resorts-internal.com:8080/download/" + reportName; // cr-java-0088
    }

    public Map<String, Object> getSystemInfo() {
        // cr-java-0111: Replaced java.util.Date/SimpleDateFormat with java.time API standardized
        // on UTC to eliminate timezone inconsistencies across distributed cloud environments.
        String timestamp = Instant.now()
                .atOffset(ZoneOffset.UTC)
                .format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss"));
        Map<String, Object> info = new HashMap<>();
        // cr-java-0061: Replaced hardcoded REPORT_BASE_PATH and BACKUP_PATH with S3 bucket references.
        info.put("reportBucket", reportsBucket);
        info.put("backupBucket", backupBucket);
        info.put("serverPort", serverPort);
        info.put("generatedAt", timestamp);
        return info;
    }
}
