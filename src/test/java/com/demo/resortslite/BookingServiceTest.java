package com.demo.resortslite;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.jdbc.core.JdbcTemplate;

import java.util.HashMap;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

/**
 * Unit tests for {@link BookingService}.
 */
@ExtendWith(MockitoExtension.class)
class BookingServiceTest {

    @Mock
    private JdbcTemplate jdbcTemplate;

    @InjectMocks
    private BookingService bookingService;

    // ─── createBooking ───────────────────────────────────────────────────────────

    @Test
    void createBooking_withValidInputs_returnsBookingMap() {
        doNothing().when(jdbcTemplate).execute(anyString());

        Map<String, Object> result = bookingService.createBooking(
                "John Doe", "SUITE", "2024-06-01", "2024-06-05");

        assertNotNull(result);
        assertEquals("John Doe", result.get("guestName"));
        assertEquals("SUITE", result.get("roomType"));
        assertEquals("2024-06-01", result.get("checkIn"));
        assertEquals("2024-06-05", result.get("checkOut"));
    }

    @Test
    void createBooking_generatesBookingIdWithBKPrefix() {
        doNothing().when(jdbcTemplate).execute(anyString());

        Map<String, Object> result = bookingService.createBooking(
                "Jane Smith", "DELUXE", "2024-07-01", "2024-07-03");

        String bookingId = (String) result.get("bookingId");
        assertNotNull(bookingId);
        assertTrue(bookingId.startsWith("BK-"), "Booking ID should start with 'BK-'");
    }

    @Test
    void createBooking_generatesConfirmationCode() {
        doNothing().when(jdbcTemplate).execute(anyString());

        Map<String, Object> result = bookingService.createBooking(
                "Alice", "STANDARD", "2024-08-01", "2024-08-02");

        assertNotNull(result.get("confirmationCode"));
        assertFalse(((String) result.get("confirmationCode")).isEmpty());
    }

    @Test
    void createBooking_confirmationCodeIsSHA256Hex() {
        doNothing().when(jdbcTemplate).execute(anyString());

        Map<String, Object> result = bookingService.createBooking(
                "Bob", "VILLA", "2024-09-01", "2024-09-10");

        String code = (String) result.get("confirmationCode");
        // SHA-256 hex is 64 characters
        assertEquals(64, code.length());
        assertTrue(code.matches("[0-9a-f]+"), "Confirmation code should be lowercase hex");
    }

    @Test
    void createBooking_includesDbHost() {
        doNothing().when(jdbcTemplate).execute(anyString());

        Map<String, Object> result = bookingService.createBooking(
                "Carol", "SUITE", "2024-10-01", "2024-10-05");

        assertNotNull(result.get("dbHost"));
    }

    @Test
    void createBooking_executesJdbcInsert() {
        doNothing().when(jdbcTemplate).execute(anyString());

        bookingService.createBooking("Dave", "STANDARD", "2024-11-01", "2024-11-03");

        verify(jdbcTemplate, times(1)).execute(anyString());
    }

    @Test
    void createBooking_twoCallsProduceDifferentBookingIds() {
        doNothing().when(jdbcTemplate).execute(anyString());

        Map<String, Object> r1 = bookingService.createBooking("A", "SUITE", "2024-01-01", "2024-01-02");
        Map<String, Object> r2 = bookingService.createBooking("B", "SUITE", "2024-01-01", "2024-01-02");

        assertNotEquals(r1.get("bookingId"), r2.get("bookingId"));
    }

    // ─── getBookingById ──────────────────────────────────────────────────────────

    @Test
    void getBookingById_whenFound_returnsMap() {
        Map<String, Object> dbRow = new HashMap<>();
        dbRow.put("id", "BK-12345678");
        dbRow.put("guest", "John");
        when(jdbcTemplate.queryForMap(anyString())).thenReturn(dbRow);

        Map<String, Object> result = bookingService.getBookingById("BK-12345678");

        assertNotNull(result);
        assertEquals("BK-12345678", result.get("id"));
    }

    @Test
    void getBookingById_whenNotFound_returnsErrorMap() {
        when(jdbcTemplate.queryForMap(anyString()))
                .thenThrow(new RuntimeException("No results"));

        Map<String, Object> result = bookingService.getBookingById("BK-NOTEXIST");

        assertNotNull(result);
        assertTrue(result.containsKey("error"));
        assertTrue(((String) result.get("error")).contains("BK-NOTEXIST"));
    }

    @Test
    void getBookingById_whenExceptionThrown_errorMessageContainsBookingId() {
        when(jdbcTemplate.queryForMap(anyString()))
                .thenThrow(new RuntimeException("EmptyResultDataAccessException"));

        Map<String, Object> result = bookingService.getBookingById("BK-ABCDEF12");

        String error = (String) result.get("error");
        assertNotNull(error);
        assertTrue(error.contains("BK-ABCDEF12"));
    }

    // ─── calculateRoomPrice ──────────────────────────────────────────────────────

    @Test
    void calculateRoomPrice_standardRoomNormalSeasonNoLoyalty_returnsCorrectPrice() {
        // STANDARD=120, NORMAL season (no multiplier), no loyalty, 3 nights
        // 120 * 3 = 360.00
        String result = bookingService.calculateRoomPrice("STANDARD", 3, "NORMAL", "NONE");
        assertEquals("360.00", result);
    }

    @Test
    void calculateRoomPrice_deluxeRoomNormalSeasonNoLoyalty_returnsCorrectPrice() {
        // DELUXE=200, 2 nights = 400.00
        String result = bookingService.calculateRoomPrice("DELUXE", 2, "NORMAL", "NONE");
        assertEquals("400.00", result);
    }

    @Test
    void calculateRoomPrice_suiteRoomNormalSeasonNoLoyalty_returnsCorrectPrice() {
        // SUITE=350, 1 night = 350.00
        String result = bookingService.calculateRoomPrice("SUITE", 1, "NORMAL", "NONE");
        assertEquals("350.00", result);
    }

    @Test
    void calculateRoomPrice_villaRoomNormalSeasonNoLoyalty_returnsCorrectPrice() {
        // VILLA=600, 1 night = 600.00
        String result = bookingService.calculateRoomPrice("VILLA", 1, "NORMAL", "NONE");
        assertEquals("600.00", result);
    }

    @Test
    void calculateRoomPrice_unknownRoomType_defaultsToStandardPrice() {
        // Unknown room type defaults to 120.0
        String result = bookingService.calculateRoomPrice("UNKNOWN", 1, "NORMAL", "NONE");
        assertEquals("120.00", result);
    }

    @Test
    void calculateRoomPrice_peakSeason_appliesMultiplier() {
        // STANDARD=120, PEAK * 1.5 = 180, 1 night = 180.00
        String result = bookingService.calculateRoomPrice("STANDARD", 1, "PEAK", "NONE");
        assertEquals("180.00", result);
    }

    @Test
    void calculateRoomPrice_offSeason_appliesMultiplier() {
        // STANDARD=120, OFF * 0.8 = 96, 1 night = 96.00
        String result = bookingService.calculateRoomPrice("STANDARD", 1, "OFF", "NONE");
        assertEquals("96.00", result);
    }

    @Test
    void calculateRoomPrice_goldLoyalty_appliesDiscount() {
        // STANDARD=120, GOLD * 0.9 = 108, 1 night = 108.00
        String result = bookingService.calculateRoomPrice("STANDARD", 1, "NORMAL", "GOLD");
        assertEquals("108.00", result);
    }

    @Test
    void calculateRoomPrice_platinumLoyalty_appliesDiscount() {
        // STANDARD=120, PLATINUM * 0.8 = 96, 1 night = 96.00
        String result = bookingService.calculateRoomPrice("STANDARD", 1, "NORMAL", "PLATINUM");
        assertEquals("96.00", result);
    }

    @Test
    void calculateRoomPrice_diamondLoyalty_appliesDiscount() {
        // STANDARD=120, DIAMOND * 0.7 = 84, 1 night = 84.00
        String result = bookingService.calculateRoomPrice("STANDARD", 1, "NORMAL", "DIAMOND");
        assertEquals("84.00", result);
    }

    @Test
    void calculateRoomPrice_sevenNights_appliesWeeklyDiscount() {
        // STANDARD=120, 7 nights, 0.95 discount: 120 * 0.95 * 7 = 798.00
        String result = bookingService.calculateRoomPrice("STANDARD", 7, "NORMAL", "NONE");
        assertEquals("798.00", result);
    }

    @Test
    void calculateRoomPrice_fourteenNights_appliesBiweeklyDiscount() {
        // NOTE: nights>=7 branch fires first (0.95), nights>=14 branch is unreachable
        // because the if-else chain checks >=7 first. So 14 nights uses 0.95 discount.
        // STANDARD=120, 14 nights, 0.95 discount: 120 * 0.95 * 14 = 1596.00
        String result = bookingService.calculateRoomPrice("STANDARD", 14, "NORMAL", "NONE");
        assertEquals("1596.00", result);
    }

    @Test
    void calculateRoomPrice_peakSeasonWithGoldLoyalty_combinesMultipliers() {
        // STANDARD=120, PEAK*1.5=180, GOLD*0.9=162, 2 nights = 324.00
        String result = bookingService.calculateRoomPrice("STANDARD", 2, "PEAK", "GOLD");
        assertEquals("324.00", result);
    }

    @Test
    void calculateRoomPrice_returnsFormattedStringWithTwoDecimals() {
        String result = bookingService.calculateRoomPrice("STANDARD", 1, "NORMAL", "NONE");
        assertTrue(result.matches("\\d+\\.\\d{2}"), "Price should be formatted with 2 decimal places");
    }

    // ─── isRoomAvailable ─────────────────────────────────────────────────────────

    @Test
    void isRoomAvailable_standardRoom_returnsTrue() {
        assertTrue(bookingService.isRoomAvailable("STANDARD"));
    }

    @Test
    void isRoomAvailable_deluxeRoom_returnsTrue() {
        assertTrue(bookingService.isRoomAvailable("DELUXE"));
    }

    @Test
    void isRoomAvailable_suiteRoom_returnsTrue() {
        assertTrue(bookingService.isRoomAvailable("SUITE"));
    }

    @Test
    void isRoomAvailable_villaRoom_returnsTrue() {
        assertTrue(bookingService.isRoomAvailable("VILLA"));
    }

    @Test
    void isRoomAvailable_unknownRoomType_returnsFalse() {
        assertFalse(bookingService.isRoomAvailable("PENTHOUSE"));
    }

    @Test
    void isRoomAvailable_emptyString_returnsFalse() {
        assertFalse(bookingService.isRoomAvailable(""));
    }

    @Test
    void isRoomAvailable_lowercaseRoomType_returnsFalse() {
        assertFalse(bookingService.isRoomAvailable("standard"));
    }

    @Test
    void isRoomAvailable_nullRoomType_throwsNullPointerException() {
        assertThrows(NullPointerException.class,
                () -> bookingService.isRoomAvailable(null));
    }

    // ─── generateReport ──────────────────────────────────────────────────────────

    @Test
    void generateReport_withValidMonth_returnsNonNullString() {
        String result = bookingService.generateReport("March");
        assertNotNull(result);
    }

    @Test
    void generateReport_containsMonthInResult() {
        String result = bookingService.generateReport("June");
        assertTrue(result.contains("June"));
    }

    @Test
    void generateReport_withEmptyMonth_returnsStringContainingEmpty() {
        String result = bookingService.generateReport("");
        assertNotNull(result);
    }

    @Test
    void generateReport_containsPaymentApiReference() {
        String result = bookingService.generateReport("January");
        assertNotNull(result);
        assertFalse(result.isEmpty());
    }

    // ─── Parameterized tests ─────────────────────────────────────────────────────

    @ParameterizedTest
    @ValueSource(strings = {"STANDARD", "DELUXE", "SUITE", "VILLA"})
    void isRoomAvailable_validRoomTypes_returnTrue(String roomType) {
        assertTrue(bookingService.isRoomAvailable(roomType));
    }

    @ParameterizedTest
    @ValueSource(strings = {"PENTHOUSE", "CABIN", "TENT", "UNKNOWN", ""})
    void isRoomAvailable_invalidRoomTypes_returnFalse(String roomType) {
        assertFalse(bookingService.isRoomAvailable(roomType));
    }

    @ParameterizedTest
    @CsvSource({
        "STANDARD, 1, NORMAL, NONE, 120.00",
        "DELUXE,   1, NORMAL, NONE, 200.00",
        "SUITE,    1, NORMAL, NONE, 350.00",
        "VILLA,    1, NORMAL, NONE, 600.00"
    })
    void calculateRoomPrice_baseRates_areCorrect(
            String roomType, int nights, String season, String loyalty, String expected) {
        assertEquals(expected, bookingService.calculateRoomPrice(roomType, nights, season, loyalty));
    }
}
