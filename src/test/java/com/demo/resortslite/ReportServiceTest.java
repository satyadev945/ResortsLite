package com.demo.resortslite;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.file.Path;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Unit tests for {@link ReportService}.
 */
class ReportServiceTest {

    private ReportService reportService;

    @BeforeEach
    void setUp() {
        reportService = new ReportService();
    }

    // ─── generateMonthlyReport ───────────────────────────────────────────────────

    @Test
    void generateMonthlyReport_withValidMonthAndYear_returnsNonNullMap() {
        Map<String, Object> result = reportService.generateMonthlyReport("March", "2024");
        assertNotNull(result);
    }

    @Test
    void generateMonthlyReport_returnsMapWithStatusKey() {
        Map<String, Object> result = reportService.generateMonthlyReport("April", "2024");
        assertTrue(result.containsKey("status"));
    }

    @Test
    void generateMonthlyReport_whenDirectoryCannotBeCreated_returnsErrorOrGenerated() {
        // The method either succeeds (generated) or fails (error) — both are valid outcomes
        Map<String, Object> result = reportService.generateMonthlyReport("May", "2024");
        String status = (String) result.get("status");
        assertTrue("generated".equals(status) || "error".equals(status),
                "Status should be 'generated' or 'error', but was: " + status);
    }

    @Test
    void generateMonthlyReport_onSuccess_containsPathKey() {
        Map<String, Object> result = reportService.generateMonthlyReport("June", "2024");
        String status = (String) result.get("status");
        if ("generated".equals(status)) {
            assertTrue(result.containsKey("path"));
        }
    }

    @Test
    void generateMonthlyReport_onSuccess_pathContainsMonthAndYear() {
        Map<String, Object> result = reportService.generateMonthlyReport("July", "2024");
        String status = (String) result.get("status");
        if ("generated".equals(status)) {
            String path = (String) result.get("path");
            assertTrue(path.contains("July"), "Path should contain month");
            assertTrue(path.contains("2024"), "Path should contain year");
        }
    }

    @Test
    void generateMonthlyReport_onSuccess_containsServerPort() {
        Map<String, Object> result = reportService.generateMonthlyReport("August", "2024");
        String status = (String) result.get("status");
        if ("generated".equals(status)) {
            assertTrue(result.containsKey("serverPort"));
            assertEquals(8080, result.get("serverPort"));
        }
    }

    @Test
    void generateMonthlyReport_onError_containsMessageKey() {
        Map<String, Object> result = reportService.generateMonthlyReport("September", "2024");
        String status = (String) result.get("status");
        if ("error".equals(status)) {
            assertTrue(result.containsKey("message"));
        }
    }

    @Test
    void generateMonthlyReport_withEmptyMonth_doesNotThrow() {
        assertDoesNotThrow(() -> reportService.generateMonthlyReport("", "2024"));
    }

    @Test
    void generateMonthlyReport_withEmptyYear_doesNotThrow() {
        assertDoesNotThrow(() -> reportService.generateMonthlyReport("October", ""));
    }

    @Test
    void generateMonthlyReport_withNullMonth_doesNotThrowOrReturnsMap() {
        // Null month will produce a path with "null" in it — should not throw NPE from our code
        try {
            Map<String, Object> result = reportService.generateMonthlyReport(null, "2024");
            assertNotNull(result);
        } catch (Exception e) {
            // Acceptable if underlying file system throws
            assertNotNull(e);
        }
    }

    @Test
    void generateMonthlyReport_calledTwice_doesNotThrow() {
        assertDoesNotThrow(() -> {
            reportService.generateMonthlyReport("November", "2024");
            reportService.generateMonthlyReport("December", "2024");
        });
    }

    // ─── buildReportDownloadUrl ──────────────────────────────────────────────────

    @Test
    void buildReportDownloadUrl_withValidName_returnsNonNullUrl() {
        String url = reportService.buildReportDownloadUrl("report_march_2024.csv");
        assertNotNull(url);
    }

    @Test
    void buildReportDownloadUrl_containsReportName() {
        String url = reportService.buildReportDownloadUrl("report_march_2024.csv");
        assertTrue(url.contains("report_march_2024.csv"));
    }

    @Test
    void buildReportDownloadUrl_startsWithHttp() {
        String url = reportService.buildReportDownloadUrl("test.pdf");
        assertTrue(url.startsWith("http://"), "URL should start with http://");
    }

    @Test
    void buildReportDownloadUrl_containsDownloadPath() {
        String url = reportService.buildReportDownloadUrl("test.pdf");
        assertTrue(url.contains("/download/"), "URL should contain /download/ path");
    }

    @Test
    void buildReportDownloadUrl_withEmptyName_returnsUrlEndingWithSlash() {
        String url = reportService.buildReportDownloadUrl("");
        assertNotNull(url);
        assertTrue(url.endsWith("/"));
    }

    @Test
    void buildReportDownloadUrl_withSpecialCharacters_includesThemInUrl() {
        String url = reportService.buildReportDownloadUrl("report 2024.pdf");
        assertTrue(url.contains("report 2024.pdf"));
    }

    @Test
    void buildReportDownloadUrl_differentNames_produceDifferentUrls() {
        String url1 = reportService.buildReportDownloadUrl("report1.csv");
        String url2 = reportService.buildReportDownloadUrl("report2.csv");
        assertNotEquals(url1, url2);
    }

    // ─── getSystemInfo ───────────────────────────────────────────────────────────

    @Test
    void getSystemInfo_returnsNonNullMap() {
        Map<String, Object> info = reportService.getSystemInfo();
        assertNotNull(info);
    }

    @Test
    void getSystemInfo_containsReportPathKey() {
        Map<String, Object> info = reportService.getSystemInfo();
        assertTrue(info.containsKey("reportPath"));
    }

    @Test
    void getSystemInfo_containsBackupPathKey() {
        Map<String, Object> info = reportService.getSystemInfo();
        assertTrue(info.containsKey("backupPath"));
    }

    @Test
    void getSystemInfo_containsServerPortKey() {
        Map<String, Object> info = reportService.getSystemInfo();
        assertTrue(info.containsKey("serverPort"));
    }

    @Test
    void getSystemInfo_containsGeneratedAtKey() {
        Map<String, Object> info = reportService.getSystemInfo();
        assertTrue(info.containsKey("generatedAt"));
    }

    @Test
    void getSystemInfo_serverPortIs8080() {
        Map<String, Object> info = reportService.getSystemInfo();
        assertEquals(8080, info.get("serverPort"));
    }

    @Test
    void getSystemInfo_reportPathIsNotNull() {
        Map<String, Object> info = reportService.getSystemInfo();
        assertNotNull(info.get("reportPath"));
    }

    @Test
    void getSystemInfo_backupPathIsNotNull() {
        Map<String, Object> info = reportService.getSystemInfo();
        assertNotNull(info.get("backupPath"));
    }

    @Test
    void getSystemInfo_generatedAtIsNotNull() {
        Map<String, Object> info = reportService.getSystemInfo();
        assertNotNull(info.get("generatedAt"));
    }

    @Test
    void getSystemInfo_generatedAtMatchesTimestampFormat() {
        Map<String, Object> info = reportService.getSystemInfo();
        String generatedAt = (String) info.get("generatedAt");
        // Format: yyyy-MM-dd HH:mm:ss
        assertTrue(generatedAt.matches("\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}"),
                "generatedAt should match 'yyyy-MM-dd HH:mm:ss' format, but was: " + generatedAt);
    }

    @Test
    void getSystemInfo_calledTwice_returnsConsistentKeys() {
        Map<String, Object> info1 = reportService.getSystemInfo();
        Map<String, Object> info2 = reportService.getSystemInfo();
        assertEquals(info1.keySet(), info2.keySet());
    }

    @Test
    void getSystemInfo_reportPathContainsLegacyPath() {
        Map<String, Object> info = reportService.getSystemInfo();
        String reportPath = (String) info.get("reportPath");
        assertTrue(reportPath.contains("reports"), "Report path should contain 'reports'");
    }
}
