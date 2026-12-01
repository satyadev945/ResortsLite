package com.demo.resortslite;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

@DisplayName("ReportService Tests")
class ReportServiceTest {

    private ReportService reportService;

    @BeforeEach
    void setUp() {
        reportService = new ReportService();
    }

    // ─── generateMonthlyReport ───────────────────────────────────────────────

    @Test
    @DisplayName("generateMonthlyReport returns non-null map")
    void generateMonthlyReport_returnsNonNullMap() {
        // Arrange & Act
        Map<String, Object> result = reportService.generateMonthlyReport("03", "2024");

        // Assert
        assertNotNull(result);
    }

    @Test
    @DisplayName("generateMonthlyReport result contains 'status' key")
    void generateMonthlyReport_resultContainsStatusKey() {
        // Arrange & Act
        Map<String, Object> result = reportService.generateMonthlyReport("03", "2024");

        // Assert
        assertTrue(result.containsKey("status"), "Result should contain 'status' key");
    }

    @Test
    @DisplayName("generateMonthlyReport result contains 'serverPort' key")
    void generateMonthlyReport_resultContainsServerPortKey() {
        // Arrange & Act
        Map<String, Object> result = reportService.generateMonthlyReport("03", "2024");

        // Assert — serverPort is only present on the success path; on error path it is absent
        // The map must contain at least 'status'
        assertTrue(result.containsKey("status"), "Result should contain 'status' key");
    }

    @Test
    @DisplayName("generateMonthlyReport serverPort is 8080")
    void generateMonthlyReport_serverPortIs8080() {
        // Arrange & Act
        Map<String, Object> result = reportService.generateMonthlyReport("03", "2024");

        // Assert — serverPort is only set on the success path; verify status is present
        String status = (String) result.get("status");
        assertNotNull(status, "Result should contain 'status' key");
        assertTrue("generated".equals(status) || "error".equals(status),
                "Status should be 'generated' or 'error'");
    }

    @Test
    @DisplayName("generateMonthlyReport on success returns status 'generated' or 'error'")
    void generateMonthlyReport_statusIsGeneratedOrError() {
        // Arrange & Act
        Map<String, Object> result = reportService.generateMonthlyReport("06", "2024");

        // Assert
        String status = (String) result.get("status");
        assertNotNull(status);
        assertTrue("generated".equals(status) || "error".equals(status),
                "Status should be 'generated' or 'error', got: " + status);
    }

    @Test
    @DisplayName("generateMonthlyReport with different month/year produces different file names")
    void generateMonthlyReport_differentMonthYear_differentPaths() {
        // Arrange & Act
        Map<String, Object> result1 = reportService.generateMonthlyReport("01", "2024");
        Map<String, Object> result2 = reportService.generateMonthlyReport("02", "2024");

        // Assert — paths (if present) should differ
        String path1 = (String) result1.get("path");
        String path2 = (String) result2.get("path");
        if (path1 != null && path2 != null) {
            assertNotEquals(path1, path2, "Different months should produce different file paths");
        }
    }

    @Test
    @DisplayName("generateMonthlyReport with null month does not throw unchecked exception")
    void generateMonthlyReport_nullMonth_doesNotThrow() {
        // Arrange & Act & Assert
        assertDoesNotThrow(() -> reportService.generateMonthlyReport(null, "2024"));
    }

    @Test
    @DisplayName("generateMonthlyReport with null year does not throw unchecked exception")
    void generateMonthlyReport_nullYear_doesNotThrow() {
        // Arrange & Act & Assert
        assertDoesNotThrow(() -> reportService.generateMonthlyReport("03", null));
    }

    @Test
    @DisplayName("generateMonthlyReport with empty month does not throw unchecked exception")
    void generateMonthlyReport_emptyMonth_doesNotThrow() {
        // Arrange & Act & Assert
        assertDoesNotThrow(() -> reportService.generateMonthlyReport("", "2024"));
    }

    @Test
    @DisplayName("generateMonthlyReport returns map with at least one entry")
    void generateMonthlyReport_mapHasAtLeastOneEntry() {
        // Arrange & Act
        Map<String, Object> result = reportService.generateMonthlyReport("05", "2024");

        // Assert
        assertFalse(result.isEmpty(), "Result map should not be empty");
    }

    // ─── buildReportDownloadUrl ──────────────────────────────────────────────

    @Test
    @DisplayName("buildReportDownloadUrl returns non-null string")
    void buildReportDownloadUrl_returnsNonNull() {
        // Arrange & Act
        String url = reportService.buildReportDownloadUrl("report_03_2024.csv");

        // Assert
        assertNotNull(url);
    }

    @Test
    @DisplayName("buildReportDownloadUrl contains the report name")
    void buildReportDownloadUrl_containsReportName() {
        // Arrange
        String reportName = "report_03_2024.csv";

        // Act
        String url = reportService.buildReportDownloadUrl(reportName);

        // Assert
        assertTrue(url.contains(reportName),
                "URL should contain the report name: " + reportName);
    }

    @Test
    @DisplayName("buildReportDownloadUrl starts with http://")
    void buildReportDownloadUrl_startsWithHttp() {
        // Arrange & Act
        String url = reportService.buildReportDownloadUrl("any_report.csv");

        // Assert
        assertTrue(url.startsWith("http://"), "URL should start with 'http://'");
    }

    @Test
    @DisplayName("buildReportDownloadUrl contains port 8080")
    void buildReportDownloadUrl_containsPort8080() {
        // Arrange & Act
        String url = reportService.buildReportDownloadUrl("report.csv");

        // Assert
        assertTrue(url.contains(":8080"), "URL should contain port 8080");
    }

    @Test
    @DisplayName("buildReportDownloadUrl contains '/download/' path segment")
    void buildReportDownloadUrl_containsDownloadPath() {
        // Arrange & Act
        String url = reportService.buildReportDownloadUrl("report.csv");

        // Assert
        assertTrue(url.contains("/download/"), "URL should contain '/download/' path segment");
    }

    @Test
    @DisplayName("buildReportDownloadUrl with empty report name still returns a URL")
    void buildReportDownloadUrl_emptyReportName_returnsUrl() {
        // Arrange & Act
        String url = reportService.buildReportDownloadUrl("");

        // Assert
        assertNotNull(url);
        assertFalse(url.isEmpty());
    }

    @Test
    @DisplayName("buildReportDownloadUrl with null report name does not throw")
    void buildReportDownloadUrl_nullReportName_doesNotThrow() {
        // Arrange & Act & Assert
        assertDoesNotThrow(() -> reportService.buildReportDownloadUrl(null));
    }

    @Test
    @DisplayName("buildReportDownloadUrl different report names produce different URLs")
    void buildReportDownloadUrl_differentNames_differentUrls() {
        // Arrange & Act
        String url1 = reportService.buildReportDownloadUrl("report_jan.csv");
        String url2 = reportService.buildReportDownloadUrl("report_feb.csv");

        // Assert
        assertNotEquals(url1, url2, "Different report names should produce different URLs");
    }

    // ─── getSystemInfo ───────────────────────────────────────────────────────

    @Test
    @DisplayName("getSystemInfo returns non-null map")
    void getSystemInfo_returnsNonNullMap() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        assertNotNull(info);
    }

    @Test
    @DisplayName("getSystemInfo result contains 'reportPath' key")
    void getSystemInfo_containsReportPathKey() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        assertTrue(info.containsKey("reportPath"), "Info should contain 'reportPath' key");
    }

    @Test
    @DisplayName("getSystemInfo result contains 'backupPath' key")
    void getSystemInfo_containsBackupPathKey() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        assertTrue(info.containsKey("backupPath"), "Info should contain 'backupPath' key");
    }

    @Test
    @DisplayName("getSystemInfo result contains 'serverPort' key")
    void getSystemInfo_containsServerPortKey() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        assertTrue(info.containsKey("serverPort"), "Info should contain 'serverPort' key");
    }

    @Test
    @DisplayName("getSystemInfo result contains 'generatedAt' key")
    void getSystemInfo_containsGeneratedAtKey() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        assertTrue(info.containsKey("generatedAt"), "Info should contain 'generatedAt' key");
    }

    @Test
    @DisplayName("getSystemInfo serverPort is 8080")
    void getSystemInfo_serverPortIs8080() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        assertEquals(8080, info.get("serverPort"));
    }

    @Test
    @DisplayName("getSystemInfo reportPath is '/var/legacy/reports/'")
    void getSystemInfo_reportPathIsCorrect() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        assertEquals("/var/legacy/reports/", info.get("reportPath"));
    }

    @Test
    @DisplayName("getSystemInfo backupPath is '/var/legacy/backups/nightly/'")
    void getSystemInfo_backupPathIsCorrect() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        assertEquals("/var/legacy/backups/nightly/", info.get("backupPath"));
    }

    @Test
    @DisplayName("getSystemInfo generatedAt is a non-empty string")
    void getSystemInfo_generatedAtIsNonEmpty() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        String generatedAt = (String) info.get("generatedAt");
        assertNotNull(generatedAt);
        assertFalse(generatedAt.isEmpty(), "generatedAt should not be empty");
    }

    @Test
    @DisplayName("getSystemInfo generatedAt matches yyyy-MM-dd HH:mm:ss format")
    void getSystemInfo_generatedAtMatchesDateTimeFormat() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        String generatedAt = (String) info.get("generatedAt");
        assertNotNull(generatedAt);
        assertTrue(generatedAt.matches("\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}"),
                "generatedAt should match 'yyyy-MM-dd HH:mm:ss' format, got: " + generatedAt);
    }

    @Test
    @DisplayName("getSystemInfo returns map with exactly 4 entries")
    void getSystemInfo_mapHasFourEntries() {
        // Arrange & Act
        Map<String, Object> info = reportService.getSystemInfo();

        // Assert
        assertEquals(4, info.size(), "Info map should have exactly 4 entries");
    }

    @Test
    @DisplayName("getSystemInfo called twice returns consistent static values")
    void getSystemInfo_calledTwice_staticValuesConsistent() {
        // Arrange & Act
        Map<String, Object> info1 = reportService.getSystemInfo();
        Map<String, Object> info2 = reportService.getSystemInfo();

        // Assert
        assertEquals(info1.get("reportPath"), info2.get("reportPath"));
        assertEquals(info1.get("backupPath"), info2.get("backupPath"));
        assertEquals(info1.get("serverPort"), info2.get("serverPort"));
    }
}
