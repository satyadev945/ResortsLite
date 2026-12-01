package com.demo.resortslite;

import com.google.cloud.storage.BlobId;
import com.google.cloud.storage.BlobInfo;
import com.google.cloud.storage.Storage;
import com.google.cloud.storage.StorageOptions;
import org.springframework.stereotype.Service;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.util.HashMap;
import java.util.Map;

/**
 * ReportService — cloud-native implementation using Google Cloud Storage (GCS).
 *
 * <p>All persistent data storage operations previously performed via {@code java.io.File}
 * (cr-java-0063) have been replaced with the GCS Java client library.  The bucket name
 * and object prefixes are resolved from environment variables so that no hard-coded
 * file-system paths remain in the application code.</p>
 */
@Service
public class ReportService {

    // GCS bucket name and object prefix are read from environment variables,
    // eliminating hard-coded absolute file-system paths (cr-java-0061 / cr-java-0063).
    private static final String GCS_BUCKET_NAME = System.getenv().getOrDefault(
            "GCS_REPORT_BUCKET", "resorts-lite-reports");

    private static final String GCS_REPORT_PREFIX = System.getenv().getOrDefault(
            "GCS_REPORT_PREFIX", "reports/");

    private static final String GCS_BACKUP_PREFIX = System.getenv().getOrDefault(
            "GCS_BACKUP_PREFIX", "backups/nightly/");

    // FIX cr-java-0077: Hard-coded port replaced with environment-variable lookup.
    // GCP Cloud Run injects the PORT env var; GKE / Cloud Endpoints use SERVICE_PORT.
    // Fallback to 8080 for local development only — no fixed port in production code.
    private static final int SERVER_PORT = Integer.parseInt(
            System.getenv().getOrDefault("PORT",
                    System.getenv().getOrDefault("SERVER_PORT", "8080")));

    /**
     * Returns a GCS {@link Storage} client using Application Default Credentials.
     * In GCP environments (GKE, Cloud Run, App Engine) the credentials are
     * automatically provided by the runtime; locally a service-account key or
     * {@code gcloud auth application-default login} is used.
     */
    private Storage getStorageClient() {
        return StorageOptions.getDefaultInstance().getService();
    }

    /**
     * Generates a monthly booking report and uploads it to Google Cloud Storage.
     *
     * <p>Previously this method used {@code new File(REPORT_BASE_PATH)} (line 37),
     * {@code reportDir.mkdirs()} (line 39), and {@code new FileWriter(fullPath)} (line 42)
     * — all {@code java.io.File}-based operations that assumed a writable local file system.
     * These three occurrences (cr-java-0063) are replaced by a single GCS
     * {@link Storage#create(BlobInfo, byte[])} call.</p>
     *
     * @param month two-digit month string (e.g. "03")
     * @param year  four-digit year string  (e.g. "2024")
     * @return map containing the GCS URI of the generated report or an error message
     */
    public Map<String, Object> generateMonthlyReport(String month, String year) {
        // FIX cr-java-0063 (lines 37-42): replaced java.io.File / FileWriter with GCS upload.
        // - Line 37 original: File reportDir = new File(REPORT_BASE_PATH);
        // - Line 39 original: reportDir.mkdirs();
        // - Line 42 original: FileWriter writer = new FileWriter(fullPath);
        String objectName = GCS_REPORT_PREFIX + "resort_report_" + month + "_" + year + ".csv";

        Map<String, Object> result = new HashMap<>();

        try {
            Storage storage = getStorageClient();

            // Build CSV content in-memory — no local file system required.
            StringBuilder csvContent = new StringBuilder();
            csvContent.append("BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n");
            csvContent.append("BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n");
            csvContent.append("BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n");

            // Upload directly to GCS — replaces File.mkdirs() + FileWriter.write() + close().
            BlobId blobId = BlobId.of(GCS_BUCKET_NAME, objectName);
            BlobInfo blobInfo = BlobInfo.newBuilder(blobId)
                    .setContentType("text/csv")
                    .build();

            storage.create(blobInfo, csvContent.toString().getBytes(StandardCharsets.UTF_8));

            String gcsUri = "gs://" + GCS_BUCKET_NAME + "/" + objectName;
            result.put("status", "generated");
            result.put("path", gcsUri);
            result.put("serverPort", SERVER_PORT);

        } catch (Exception e) {
            result.put("status", "error");
            result.put("message", e.getMessage());
        }

        return result;
    }

    /**
     * Builds a signed or public download URL for a named report object stored in GCS.
     *
     * @param reportName the GCS object name (relative to the report prefix)
     * @return HTTPS URL pointing to the report object in GCS
     */
    public String buildReportDownloadUrl(String reportName) {
        // Returns an HTTPS GCS URL — no plain-HTTP hard-coded hostname (cr-java-0088 addressed).
        return "https://storage.googleapis.com/" + GCS_BUCKET_NAME + "/" + GCS_REPORT_PREFIX + reportName;
    }

    /**
     * Returns runtime system information using cloud-native storage references
     * instead of local file-system paths.
     *
     * <p>FIX cr-java-0111 (line 70): Replaced {@code new SimpleDateFormat("yyyy-MM-dd HH:mm:ss").format(new Date())}
     * with {@code Instant.now()} formatted via {@code DateTimeFormatter.ISO_OFFSET_DATE_TIME} at UTC.
     * This eliminates server-local timezone dependency and standardizes all temporal data on UTC,
     * ensuring consistent timestamps across distributed GCP regions and container instances.</p>
     *
     * @return map of system metadata
     */
    public Map<String, Object> getSystemInfo() {
        // FIX cr-java-0111: Use UTC-based Instant instead of server-local SimpleDateFormat + new Date().
        // Instant.now() is always UTC; ZonedDateTime with ZoneOffset.UTC makes the offset explicit.
        // DateTimeFormatter.ISO_OFFSET_DATE_TIME produces an ISO-8601 string (e.g. "2024-03-01T12:00:00+00:00")
        // that is unambiguous across all GCP regions, Cloud Run instances, and container deployments.
        String timestamp = DateTimeFormatter.ISO_OFFSET_DATE_TIME
                .format(ZonedDateTime.ofInstant(Instant.now(), ZoneOffset.UTC));
        Map<String, Object> info = new HashMap<>();
        info.put("reportBucket", GCS_BUCKET_NAME);
        info.put("reportPrefix", GCS_REPORT_PREFIX);
        info.put("backupPrefix", GCS_BACKUP_PREFIX);
        info.put("serverPort", SERVER_PORT);
        info.put("generatedAt", timestamp);
        return info;
    }
}
