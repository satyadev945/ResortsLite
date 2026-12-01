package com.demo.resortslite;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.HashMap;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
@DisplayName("BookingService Tests")
class BookingServiceTest {

    @Mock
    private org.springframework.jdbc.core.JdbcTemplate jdbcTemplate;

    @InjectMocks
    private BookingService bookingService;

    // ─── createBooking ───────────────────────────────────────────────────────

    @Test
    @DisplayName("createBooking returns a non-null map")
    void createBooking_returnsNonNullMap() {
        // Arrange
        when(jdbcTemplate.update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString()))
                .thenReturn(1);

        // Act
        Map<String, Object> result = bookingService.createBooking(
                "Alice", "SUITE", "2024-06-01", "2024-06-05");

        // Assert
        assertNotNull(result);
    }

    @Test
    @DisplayName("createBooking result contains bookingId starting with BK-")
    void createBooking_bookingIdStartsWithBK() {
        // Arrange
        when(jdbcTemplate.update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString()))
                .thenReturn(1);

        // Act
        Map<String, Object> result = bookingService.createBooking(
                "Alice", "SUITE", "2024-06-01", "2024-06-05");

        // Assert
        String bookingId = (String) result.get("bookingId");
        assertNotNull(bookingId);
        assertTrue(bookingId.startsWith("BK-"), "bookingId should start with 'BK-'");
    }

    @Test
    @DisplayName("createBooking result contains guestName matching input")
    void createBooking_guestNameMatchesInput() {
        // Arrange
        when(jdbcTemplate.update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString()))
                .thenReturn(1);

        // Act
        Map<String, Object> result = bookingService.createBooking(
                "Bob", "DELUXE", "2024-07-01", "2024-07-03");

        // Assert
        assertEquals("Bob", result.get("guestName"));
    }

    @Test
    @DisplayName("createBooking result contains roomType matching input")
    void createBooking_roomTypeMatchesInput() {
        // Arrange
        when(jdbcTemplate.update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString()))
                .thenReturn(1);

        // Act
        Map<String, Object> result = bookingService.createBooking(
                "Carol", "VILLA", "2024-08-01", "2024-08-10");

        // Assert
        assertEquals("VILLA", result.get("roomType"));
    }

    @Test
    @DisplayName("createBooking result contains checkIn matching input")
    void createBooking_checkInMatchesInput() {
        // Arrange
        when(jdbcTemplate.update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString()))
                .thenReturn(1);

        // Act
        Map<String, Object> result = bookingService.createBooking(
                "Dave", "STANDARD", "2024-09-01", "2024-09-04");

        // Assert
        assertEquals("2024-09-01", result.get("checkIn"));
    }

    @Test
    @DisplayName("createBooking result contains checkOut matching input")
    void createBooking_checkOutMatchesInput() {
        // Arrange
        when(jdbcTemplate.update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString()))
                .thenReturn(1);

        // Act
        Map<String, Object> result = bookingService.createBooking(
                "Eve", "STANDARD", "2024-09-01", "2024-09-04");

        // Assert
        assertEquals("2024-09-04", result.get("checkOut"));
    }

    @Test
    @DisplayName("createBooking result contains a non-null confirmationCode")
    void createBooking_confirmationCodeIsNotNull() {
        // Arrange
        when(jdbcTemplate.update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString()))
                .thenReturn(1);

        // Act
        Map<String, Object> result = bookingService.createBooking(
                "Frank", "SUITE", "2024-10-01", "2024-10-07");

        // Assert
        assertNotNull(result.get("confirmationCode"));
    }

    @Test
    @DisplayName("createBooking confirmation code is a 64-char hex string (SHA-256)")
    void createBooking_confirmationCodeIsSha256Hex() {
        // Arrange
        when(jdbcTemplate.update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString()))
                .thenReturn(1);

        // Act
        Map<String, Object> result = bookingService.createBooking(
                "Grace", "DELUXE", "2024-11-01", "2024-11-05");

        // Assert
        String code = (String) result.get("confirmationCode");
        assertNotNull(code);
        assertEquals(64, code.length(), "SHA-256 hex digest should be 64 characters");
        assertTrue(code.matches("[0-9a-f]+"), "SHA-256 hex digest should contain only hex chars");
    }

    @Test
    @DisplayName("createBooking invokes jdbcTemplate.update exactly once")
    void createBooking_invokesJdbcTemplateUpdateOnce() {
        // Arrange
        when(jdbcTemplate.update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString()))
                .thenReturn(1);

        // Act
        bookingService.createBooking("Hank", "STANDARD", "2024-12-01", "2024-12-03");

        // Assert
        verify(jdbcTemplate, times(1))
                .update(anyString(), anyString(), anyString(), anyString(), anyString(), anyString());
    }

    // ─── getBookingById ──────────────────────────────────────────────────────

    @Test
    @DisplayName("getBookingById returns map from jdbcTemplate when booking exists")
    void getBookingById_existingBooking_returnsMap() {
        // Arrange
        Map<String, Object> dbRow = new HashMap<>();
        dbRow.put("id", "BK-ABCD1234");
        dbRow.put("guest", "Ivy");
        when(jdbcTemplate.queryForMap(anyString(), anyString())).thenReturn(dbRow);

        // Act
        Map<String, Object> result = bookingService.getBookingById("BK-ABCD1234");

        // Assert
        assertNotNull(result);
        assertEquals("Ivy", result.get("guest"));
    }

    @Test
    @DisplayName("getBookingById returns error map when booking not found")
    void getBookingById_notFound_returnsErrorMap() {
        // Arrange
        when(jdbcTemplate.queryForMap(anyString(), anyString()))
                .thenThrow(new org.springframework.dao.EmptyResultDataAccessException(1));

        // Act
        Map<String, Object> result = bookingService.getBookingById("BK-UNKNOWN");

        // Assert
        assertNotNull(result);
        assertTrue(result.containsKey("error"), "Result should contain 'error' key");
        String errorMsg = (String) result.get("error");
        assertTrue(errorMsg.contains("BK-UNKNOWN"), "Error message should contain the bookingId");
    }

    @Test
    @DisplayName("getBookingById passes correct bookingId to jdbcTemplate")
    void getBookingById_passesCorrectIdToJdbc() {
        // Arrange
        Map<String, Object> dbRow = new HashMap<>();
        dbRow.put("id", "BK-TEST0001");
        when(jdbcTemplate.queryForMap(anyString(), eq("BK-TEST0001"))).thenReturn(dbRow);

        // Act
        bookingService.getBookingById("BK-TEST0001");

        // Assert
        verify(jdbcTemplate).queryForMap(anyString(), eq("BK-TEST0001"));
    }

    // ─── calculateRoomPrice ──────────────────────────────────────────────────

    @Test
    @DisplayName("calculateRoomPrice STANDARD room, NORMAL season, no loyalty, 1 night")
    void calculateRoomPrice_standard_normal_noLoyalty_1Night() {
        // Arrange & Act
        String price = bookingService.calculateRoomPrice("STANDARD", 1, "NORMAL", "NONE");

        // Assert
        assertEquals("120.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice DELUXE room, NORMAL season, no loyalty, 1 night")
    void calculateRoomPrice_deluxe_normal_noLoyalty_1Night() {
        // Arrange & Act
        String price = bookingService.calculateRoomPrice("DELUXE", 1, "NORMAL", "NONE");

        // Assert
        assertEquals("200.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice SUITE room, NORMAL season, no loyalty, 1 night")
    void calculateRoomPrice_suite_normal_noLoyalty_1Night() {
        // Arrange & Act
        String price = bookingService.calculateRoomPrice("SUITE", 1, "NORMAL", "NONE");

        // Assert
        assertEquals("350.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice VILLA room, NORMAL season, no loyalty, 1 night")
    void calculateRoomPrice_villa_normal_noLoyalty_1Night() {
        // Arrange & Act
        String price = bookingService.calculateRoomPrice("VILLA", 1, "NORMAL", "NONE");

        // Assert
        assertEquals("600.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice unknown room type defaults to 120.0 base price")
    void calculateRoomPrice_unknownRoomType_defaultsToStandardPrice() {
        // Arrange & Act
        String price = bookingService.calculateRoomPrice("UNKNOWN", 1, "NORMAL", "NONE");

        // Assert
        assertEquals("120.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice PEAK season applies 1.5x multiplier")
    void calculateRoomPrice_peakSeason_appliesMultiplier() {
        // Arrange & Act
        // STANDARD(120) * PEAK(1.5) * 1 night = 180.00
        String price = bookingService.calculateRoomPrice("STANDARD", 1, "PEAK", "NONE");

        // Assert
        assertEquals("180.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice OFF season applies 0.8x multiplier")
    void calculateRoomPrice_offSeason_appliesMultiplier() {
        // Arrange & Act
        // STANDARD(120) * OFF(0.8) * 1 night = 96.00
        String price = bookingService.calculateRoomPrice("STANDARD", 1, "OFF", "NONE");

        // Assert
        assertEquals("96.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice GOLD loyalty applies 0.9x discount")
    void calculateRoomPrice_goldLoyalty_appliesDiscount() {
        // Arrange & Act
        // STANDARD(120) * GOLD(0.9) * 1 night = 108.00
        String price = bookingService.calculateRoomPrice("STANDARD", 1, "NORMAL", "GOLD");

        // Assert
        assertEquals("108.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice PLATINUM loyalty applies 0.8x discount")
    void calculateRoomPrice_platinumLoyalty_appliesDiscount() {
        // Arrange & Act
        // STANDARD(120) * PLATINUM(0.8) * 1 night = 96.00
        String price = bookingService.calculateRoomPrice("STANDARD", 1, "NORMAL", "PLATINUM");

        // Assert
        assertEquals("96.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice DIAMOND loyalty applies 0.7x discount")
    void calculateRoomPrice_diamondLoyalty_appliesDiscount() {
        // Arrange & Act
        // STANDARD(120) * DIAMOND(0.7) * 1 night = 84.00
        String price = bookingService.calculateRoomPrice("STANDARD", 1, "NORMAL", "DIAMOND");

        // Assert
        assertEquals("84.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice 7 nights applies 0.95x long-stay discount")
    void calculateRoomPrice_7Nights_appliesLongStayDiscount() {
        // Arrange & Act
        // STANDARD(120) * 0.95 * 7 = 798.00
        String price = bookingService.calculateRoomPrice("STANDARD", 7, "NORMAL", "NONE");

        // Assert
        assertEquals("798.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice 14 nights applies 0.90x long-stay discount")
    void calculateRoomPrice_14Nights_appliesLongStayDiscount() {
        // Arrange & Act
        // STANDARD(120) * 0.90 * 14 = 1512.00
        String price = bookingService.calculateRoomPrice("STANDARD", 14, "NORMAL", "NONE");

        // Assert
        assertEquals("1512.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice 6 nights does NOT apply long-stay discount")
    void calculateRoomPrice_6Nights_noLongStayDiscount() {
        // Arrange & Act
        // STANDARD(120) * 1.0 * 6 = 720.00
        String price = bookingService.calculateRoomPrice("STANDARD", 6, "NORMAL", "NONE");

        // Assert
        assertEquals("720.00", price);
    }

    @Test
    @DisplayName("calculateRoomPrice combined PEAK season + GOLD loyalty + 7 nights")
    void calculateRoomPrice_combined_peak_gold_7Nights() {
        // Arrange & Act
        // STANDARD(120) * PEAK(1.5) = 180 * GOLD(0.9) = 162 * 0.95 * 7 = 1077.30
        String price = bookingService.calculateRoomPrice("STANDARD", 7, "PEAK", "GOLD");

        // Assert
        assertEquals("1077.30", price);
    }

    @Test
    @DisplayName("calculateRoomPrice returns a formatted string with 2 decimal places")
    void calculateRoomPrice_returnsFormattedString() {
        // Arrange & Act
        String price = bookingService.calculateRoomPrice("SUITE", 3, "NORMAL", "NONE");

        // Assert
        assertNotNull(price);
        assertTrue(price.matches("\\d+\\.\\d{2}"), "Price should be formatted to 2 decimal places");
    }

    // ─── isRoomAvailable ─────────────────────────────────────────────────────

    @Test
    @DisplayName("isRoomAvailable returns true for STANDARD room type")
    void isRoomAvailable_standard_returnsTrue() {
        assertTrue(bookingService.isRoomAvailable("STANDARD"));
    }

    @Test
    @DisplayName("isRoomAvailable returns true for DELUXE room type")
    void isRoomAvailable_deluxe_returnsTrue() {
        assertTrue(bookingService.isRoomAvailable("DELUXE"));
    }

    @Test
    @DisplayName("isRoomAvailable returns true for SUITE room type")
    void isRoomAvailable_suite_returnsTrue() {
        assertTrue(bookingService.isRoomAvailable("SUITE"));
    }

    @Test
    @DisplayName("isRoomAvailable returns true for VILLA room type")
    void isRoomAvailable_villa_returnsTrue() {
        assertTrue(bookingService.isRoomAvailable("VILLA"));
    }

    @Test
    @DisplayName("isRoomAvailable returns false for unknown room type")
    void isRoomAvailable_unknown_returnsFalse() {
        assertFalse(bookingService.isRoomAvailable("PENTHOUSE"));
    }

    @Test
    @DisplayName("isRoomAvailable returns false for empty string")
    void isRoomAvailable_emptyString_returnsFalse() {
        assertFalse(bookingService.isRoomAvailable(""));
    }

    @Test
    @DisplayName("isRoomAvailable returns false for null")
    void isRoomAvailable_null_returnsFalse() {
        assertFalse(bookingService.isRoomAvailable(null));
    }

    @Test
    @DisplayName("isRoomAvailable is case-sensitive — lowercase returns false")
    void isRoomAvailable_lowercase_returnsFalse() {
        assertFalse(bookingService.isRoomAvailable("standard"));
    }

    // ─── generateReport ──────────────────────────────────────────────────────

    @Test
    @DisplayName("generateReport returns non-null string")
    void generateReport_returnsNonNull() {
        // Arrange & Act
        String result = bookingService.generateReport("2024-03");

        // Assert
        assertNotNull(result);
    }

    @Test
    @DisplayName("generateReport result contains the month parameter")
    void generateReport_containsMonth() {
        // Arrange & Act
        String result = bookingService.generateReport("2024-03");

        // Assert
        assertTrue(result.contains("2024-03"), "Report message should contain the month");
    }

    @Test
    @DisplayName("generateReport result contains 'Report generation triggered'")
    void generateReport_containsTriggerMessage() {
        // Arrange & Act
        String result = bookingService.generateReport("2024-06");

        // Assert
        assertTrue(result.contains("Report generation triggered"),
                "Report message should contain trigger text");
    }

    @Test
    @DisplayName("generateReport with empty month still returns a string")
    void generateReport_emptyMonth_returnsString() {
        // Arrange & Act
        String result = bookingService.generateReport("");

        // Assert
        assertNotNull(result);
        assertFalse(result.isEmpty());
    }
}
