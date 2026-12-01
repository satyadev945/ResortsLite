package com.demo.resortslite;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.mock.web.MockHttpSession;

import java.util.HashMap;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

/**
 * Unit tests for {@link BookingController}.
 */
@ExtendWith(MockitoExtension.class)
class BookingControllerTest {

    @Mock
    private BookingService bookingService;

    @InjectMocks
    private BookingController bookingController;

    private MockHttpSession session;

    @BeforeEach
    void setUp() {
        session = new MockHttpSession();
    }

    // ─── createBooking ───────────────────────────────────────────────────────────

    @Test
    void createBooking_withValidInputs_returnsNonNullResponse() {
        Map<String, Object> mockBooking = new HashMap<>();
        mockBooking.put("bookingId", "BK-ABCD1234");
        mockBooking.put("guestName", "John Doe");
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(mockBooking);

        Map<String, Object> response = bookingController.createBooking(
                "John Doe", "SUITE", "2024-06-01", "2024-06-05", session);

        assertNotNull(response);
    }

    @Test
    void createBooking_responseContainsStatusConfirmed() {
        Map<String, Object> mockBooking = new HashMap<>();
        mockBooking.put("bookingId", "BK-ABCD1234");
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(mockBooking);

        Map<String, Object> response = bookingController.createBooking(
                "Jane Smith", "DELUXE", "2024-07-01", "2024-07-03", session);

        assertEquals("confirmed", response.get("status"));
    }

    @Test
    void createBooking_responseContainsBookingObject() {
        Map<String, Object> mockBooking = new HashMap<>();
        mockBooking.put("bookingId", "BK-ABCD1234");
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(mockBooking);

        Map<String, Object> response = bookingController.createBooking(
                "Alice", "STANDARD", "2024-08-01", "2024-08-02", session);

        assertTrue(response.containsKey("booking"));
        assertNotNull(response.get("booking"));
    }

    @Test
    void createBooking_storesLastBookingInSession() {
        Map<String, Object> mockBooking = new HashMap<>();
        mockBooking.put("bookingId", "BK-ABCD1234");
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(mockBooking);

        bookingController.createBooking("Bob", "VILLA", "2024-09-01", "2024-09-05", session);

        assertNotNull(session.getAttribute("lastBooking"));
    }

    @Test
    void createBooking_storesGuestNameInSession() {
        Map<String, Object> mockBooking = new HashMap<>();
        mockBooking.put("bookingId", "BK-ABCD1234");
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(mockBooking);

        bookingController.createBooking("Carol", "SUITE", "2024-10-01", "2024-10-05", session);

        assertEquals("Carol", session.getAttribute("guestName"));
    }

    @Test
    void createBooking_callsBookingServiceCreateBooking() {
        Map<String, Object> mockBooking = new HashMap<>();
        mockBooking.put("bookingId", "BK-ABCD1234");
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(mockBooking);

        bookingController.createBooking("Dave", "STANDARD", "2024-11-01", "2024-11-03", session);

        verify(bookingService, times(1))
                .createBooking("Dave", "STANDARD", "2024-11-01", "2024-11-03");
    }

    @Test
    void createBooking_bookingObjectInResponseMatchesMockBooking() {
        Map<String, Object> mockBooking = new HashMap<>();
        mockBooking.put("bookingId", "BK-ABCD1234");
        mockBooking.put("guestName", "Eve");
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(mockBooking);

        Map<String, Object> response = bookingController.createBooking(
                "Eve", "SUITE", "2024-12-01", "2024-12-05", session);

        @SuppressWarnings("unchecked")
        Map<String, Object> booking = (Map<String, Object>) response.get("booking");
        assertEquals("BK-ABCD1234", booking.get("bookingId"));
    }

    // ─── getBookingStatus ────────────────────────────────────────────────────────

    @Test
    void getBookingStatus_withValidBookingId_returnsNonNullResponse() {
        Map<String, Object> mockDetails = new HashMap<>();
        mockDetails.put("id", "BK-12345678");
        when(bookingService.getBookingById("BK-12345678")).thenReturn(mockDetails);

        Map<String, Object> result = bookingController.getBookingStatus("BK-12345678", session);

        assertNotNull(result);
    }

    @Test
    void getBookingStatus_responseContainsBookingId() {
        when(bookingService.getBookingById("BK-12345678")).thenReturn(new HashMap<>());

        Map<String, Object> result = bookingController.getBookingStatus("BK-12345678", session);

        assertEquals("BK-12345678", result.get("bookingId"));
    }

    @Test
    void getBookingStatus_responseContainsDetailsKey() {
        Map<String, Object> mockDetails = new HashMap<>();
        mockDetails.put("id", "BK-12345678");
        when(bookingService.getBookingById("BK-12345678")).thenReturn(mockDetails);

        Map<String, Object> result = bookingController.getBookingStatus("BK-12345678", session);

        assertTrue(result.containsKey("details"));
    }

    @Test
    void getBookingStatus_responseContainsSessionGuestKey() {
        when(bookingService.getBookingById(anyString())).thenReturn(new HashMap<>());

        Map<String, Object> result = bookingController.getBookingStatus("BK-12345678", session);

        assertTrue(result.containsKey("sessionGuest"));
    }

    @Test
    void getBookingStatus_whenSessionHasGuestName_returnsGuestName() {
        session.setAttribute("guestName", "Frank");
        when(bookingService.getBookingById(anyString())).thenReturn(new HashMap<>());

        Map<String, Object> result = bookingController.getBookingStatus("BK-12345678", session);

        assertEquals("Frank", result.get("sessionGuest"));
    }

    @Test
    void getBookingStatus_whenSessionHasNoGuestName_returnsNull() {
        when(bookingService.getBookingById(anyString())).thenReturn(new HashMap<>());

        Map<String, Object> result = bookingController.getBookingStatus("BK-12345678", session);

        assertNull(result.get("sessionGuest"));
    }

    @Test
    void getBookingStatus_callsBookingServiceGetBookingById() {
        when(bookingService.getBookingById("BK-TESTID12")).thenReturn(new HashMap<>());

        bookingController.getBookingStatus("BK-TESTID12", session);

        verify(bookingService, times(1)).getBookingById("BK-TESTID12");
    }

    // ─── checkAvailability ───────────────────────────────────────────────────────

    @Test
    void checkAvailability_withValidRoomType_returnsNonNullResponse() {
        when(bookingService.isRoomAvailable("SUITE")).thenReturn(true);

        Map<String, Object> result = bookingController.checkAvailability("SUITE");

        assertNotNull(result);
    }

    @Test
    void checkAvailability_responseContainsRoomType() {
        when(bookingService.isRoomAvailable("DELUXE")).thenReturn(true);

        Map<String, Object> result = bookingController.checkAvailability("DELUXE");

        assertEquals("DELUXE", result.get("roomType"));
    }

    @Test
    void checkAvailability_responseContainsAvailableKey() {
        when(bookingService.isRoomAvailable("STANDARD")).thenReturn(true);

        Map<String, Object> result = bookingController.checkAvailability("STANDARD");

        assertTrue(result.containsKey("available"));
    }

    @Test
    void checkAvailability_whenRoomAvailable_returnsTrue() {
        when(bookingService.isRoomAvailable("VILLA")).thenReturn(true);

        Map<String, Object> result = bookingController.checkAvailability("VILLA");

        assertTrue((Boolean) result.get("available"));
    }

    @Test
    void checkAvailability_whenRoomNotAvailable_returnsFalse() {
        when(bookingService.isRoomAvailable("PENTHOUSE")).thenReturn(false);

        Map<String, Object> result = bookingController.checkAvailability("PENTHOUSE");

        assertFalse((Boolean) result.get("available"));
    }

    @Test
    void checkAvailability_responseContainsInventoryEndpoint() {
        when(bookingService.isRoomAvailable(anyString())).thenReturn(true);

        Map<String, Object> result = bookingController.checkAvailability("SUITE");

        assertTrue(result.containsKey("inventoryEndpoint"));
        assertNotNull(result.get("inventoryEndpoint"));
    }

    @Test
    void checkAvailability_callsBookingServiceIsRoomAvailable() {
        when(bookingService.isRoomAvailable("STANDARD")).thenReturn(true);

        bookingController.checkAvailability("STANDARD");

        verify(bookingService, times(1)).isRoomAvailable("STANDARD");
    }

    // ─── downloadReport ──────────────────────────────────────────────────────────

    @Test
    void downloadReport_withValidMonth_returnsNonNullResponse() {
        when(bookingService.generateReport("March")).thenReturn("Report generated for March");

        Map<String, Object> result = bookingController.downloadReport("March");

        assertNotNull(result);
    }

    @Test
    void downloadReport_responseContainsReportPath() {
        when(bookingService.generateReport(anyString())).thenReturn("Report generated");

        Map<String, Object> result = bookingController.downloadReport("April");

        assertTrue(result.containsKey("reportPath"));
    }

    @Test
    void downloadReport_reportPathContainsMonth() {
        when(bookingService.generateReport(anyString())).thenReturn("Report generated");

        Map<String, Object> result = bookingController.downloadReport("May");

        String reportPath = (String) result.get("reportPath");
        assertTrue(reportPath.contains("May"), "Report path should contain the month");
    }

    @Test
    void downloadReport_reportPathContainsPdfExtension() {
        when(bookingService.generateReport(anyString())).thenReturn("Report generated");

        Map<String, Object> result = bookingController.downloadReport("June");

        String reportPath = (String) result.get("reportPath");
        assertTrue(reportPath.endsWith(".pdf"), "Report path should end with .pdf");
    }

    @Test
    void downloadReport_responseContainsMessageKey() {
        when(bookingService.generateReport("July")).thenReturn("Report for July");

        Map<String, Object> result = bookingController.downloadReport("July");

        assertTrue(result.containsKey("message"));
    }

    @Test
    void downloadReport_messageMatchesServiceResponse() {
        when(bookingService.generateReport("August")).thenReturn("Report for August");

        Map<String, Object> result = bookingController.downloadReport("August");

        assertEquals("Report for August", result.get("message"));
    }

    @Test
    void downloadReport_callsBookingServiceGenerateReport() {
        when(bookingService.generateReport("September")).thenReturn("Report generated");

        bookingController.downloadReport("September");

        verify(bookingService, times(1)).generateReport("September");
    }
}
