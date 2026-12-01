package com.demo.resortslite;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import jakarta.servlet.http.HttpSession;

import java.util.HashMap;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
@DisplayName("BookingController Tests")
class BookingControllerTest {

    @Mock
    private BookingService bookingService;

    @Mock
    private HttpSession session;

    @InjectMocks
    private BookingController bookingController;

    private Map<String, Object> sampleBooking;

    @BeforeEach
    void setUp() {
        sampleBooking = new HashMap<>();
        sampleBooking.put("bookingId", "BK-ABCD1234");
        sampleBooking.put("guestName", "Alice");
        sampleBooking.put("roomType", "SUITE");
        sampleBooking.put("checkIn", "2024-06-01");
        sampleBooking.put("checkOut", "2024-06-05");
        sampleBooking.put("confirmationCode", "abc123def456");
    }

    // ─── createBooking ───────────────────────────────────────────────────────

    @Test
    @DisplayName("createBooking returns non-null response map")
    void createBooking_returnsNonNullMap() {
        // Arrange
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(sampleBooking);

        // Act
        Map<String, Object> response = bookingController.createBooking(
                "Alice", "SUITE", "2024-06-01", "2024-06-05", session);

        // Assert
        assertNotNull(response);
    }

    @Test
    @DisplayName("createBooking response contains 'status' key with value 'confirmed'")
    void createBooking_responseContainsConfirmedStatus() {
        // Arrange
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(sampleBooking);

        // Act
        Map<String, Object> response = bookingController.createBooking(
                "Alice", "SUITE", "2024-06-01", "2024-06-05", session);

        // Assert
        assertEquals("confirmed", response.get("status"));
    }

    @Test
    @DisplayName("createBooking response contains 'booking' key")
    void createBooking_responseContainsBookingKey() {
        // Arrange
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(sampleBooking);

        // Act
        Map<String, Object> response = bookingController.createBooking(
                "Alice", "SUITE", "2024-06-01", "2024-06-05", session);

        // Assert
        assertTrue(response.containsKey("booking"), "Response should contain 'booking' key");
    }

    @Test
    @DisplayName("createBooking response booking matches service return value")
    void createBooking_responseBookingMatchesServiceReturn() {
        // Arrange
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(sampleBooking);

        // Act
        Map<String, Object> response = bookingController.createBooking(
                "Alice", "SUITE", "2024-06-01", "2024-06-05", session);

        // Assert
        assertEquals(sampleBooking, response.get("booking"));
    }

    @Test
    @DisplayName("createBooking sets 'lastBooking' attribute on session")
    void createBooking_setsLastBookingOnSession() {
        // Arrange
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(sampleBooking);

        // Act
        bookingController.createBooking("Alice", "SUITE", "2024-06-01", "2024-06-05", session);

        // Assert
        verify(session).setAttribute(eq("lastBooking"), eq(sampleBooking));
    }

    @Test
    @DisplayName("createBooking sets 'guestName' attribute on session")
    void createBooking_setsGuestNameOnSession() {
        // Arrange
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(sampleBooking);

        // Act
        bookingController.createBooking("Alice", "SUITE", "2024-06-01", "2024-06-05", session);

        // Assert
        verify(session).setAttribute(eq("guestName"), eq("Alice"));
    }

    @Test
    @DisplayName("createBooking invokes bookingService.createBooking exactly once")
    void createBooking_invokesServiceOnce() {
        // Arrange
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(sampleBooking);

        // Act
        bookingController.createBooking("Bob", "DELUXE", "2024-07-01", "2024-07-03", session);

        // Assert
        verify(bookingService, times(1))
                .createBooking("Bob", "DELUXE", "2024-07-01", "2024-07-03");
    }

    @Test
    @DisplayName("createBooking response has exactly 2 keys: status and booking")
    void createBooking_responseHasTwoKeys() {
        // Arrange
        when(bookingService.createBooking(anyString(), anyString(), anyString(), anyString()))
                .thenReturn(sampleBooking);

        // Act
        Map<String, Object> response = bookingController.createBooking(
                "Carol", "VILLA", "2024-08-01", "2024-08-10", session);

        // Assert
        assertEquals(2, response.size(), "Response should have exactly 2 keys");
    }

    // ─── getBookingStatus ────────────────────────────────────────────────────

    @Test
    @DisplayName("getBookingStatus returns non-null map")
    void getBookingStatus_returnsNonNullMap() {
        // Arrange
        when(session.getAttribute("guestName")).thenReturn("Alice");
        when(bookingService.getBookingById("BK-ABCD1234")).thenReturn(sampleBooking);

        // Act
        Map<String, Object> result = bookingController.getBookingStatus("BK-ABCD1234", session);

        // Assert
        assertNotNull(result);
    }

    @Test
    @DisplayName("getBookingStatus result contains 'bookingId' key matching path variable")
    void getBookingStatus_containsBookingId() {
        // Arrange
        when(session.getAttribute("guestName")).thenReturn("Alice");
        when(bookingService.getBookingById("BK-ABCD1234")).thenReturn(sampleBooking);

        // Act
        Map<String, Object> result = bookingController.getBookingStatus("BK-ABCD1234", session);

        // Assert
        assertEquals("BK-ABCD1234", result.get("bookingId"));
    }

    @Test
    @DisplayName("getBookingStatus result contains 'sessionGuest' from session attribute")
    void getBookingStatus_containsSessionGuest() {
        // Arrange
        when(session.getAttribute("guestName")).thenReturn("Alice");
        when(bookingService.getBookingById(anyString())).thenReturn(sampleBooking);

        // Act
        Map<String, Object> result = bookingController.getBookingStatus("BK-ABCD1234", session);

        // Assert
        assertEquals("Alice", result.get("sessionGuest"));
    }

    @Test
    @DisplayName("getBookingStatus result contains 'details' from service")
    void getBookingStatus_containsDetails() {
        // Arrange
        when(session.getAttribute("guestName")).thenReturn("Alice");
        when(bookingService.getBookingById("BK-ABCD1234")).thenReturn(sampleBooking);

        // Act
        Map<String, Object> result = bookingController.getBookingStatus("BK-ABCD1234", session);

        // Assert
        assertEquals(sampleBooking, result.get("details"));
    }

    @Test
    @DisplayName("getBookingStatus with null session guest returns null sessionGuest")
    void getBookingStatus_nullSessionGuest_returnsNullSessionGuest() {
        // Arrange
        when(session.getAttribute("guestName")).thenReturn(null);
        when(bookingService.getBookingById(anyString())).thenReturn(sampleBooking);

        // Act
        Map<String, Object> result = bookingController.getBookingStatus("BK-ABCD1234", session);

        // Assert
        assertNull(result.get("sessionGuest"));
    }

    @Test
    @DisplayName("getBookingStatus invokes bookingService.getBookingById with correct id")
    void getBookingStatus_invokesServiceWithCorrectId() {
        // Arrange
        when(session.getAttribute("guestName")).thenReturn("Dave");
        when(bookingService.getBookingById("BK-XYZ9999")).thenReturn(new HashMap<>());

        // Act
        bookingController.getBookingStatus("BK-XYZ9999", session);

        // Assert
        verify(bookingService).getBookingById("BK-XYZ9999");
    }

    // ─── checkAvailability ───────────────────────────────────────────────────

    @Test
    @DisplayName("checkAvailability returns non-null map")
    void checkAvailability_returnsNonNullMap() {
        // Arrange
        when(bookingService.isRoomAvailable("SUITE")).thenReturn(true);

        // Act
        Map<String, Object> result = bookingController.checkAvailability("SUITE");

        // Assert
        assertNotNull(result);
    }

    @Test
    @DisplayName("checkAvailability result contains 'roomType' matching input")
    void checkAvailability_containsRoomType() {
        // Arrange
        when(bookingService.isRoomAvailable("DELUXE")).thenReturn(true);

        // Act
        Map<String, Object> result = bookingController.checkAvailability("DELUXE");

        // Assert
        assertEquals("DELUXE", result.get("roomType"));
    }

    @Test
    @DisplayName("checkAvailability result contains 'available' key")
    void checkAvailability_containsAvailableKey() {
        // Arrange
        when(bookingService.isRoomAvailable("STANDARD")).thenReturn(true);

        // Act
        Map<String, Object> result = bookingController.checkAvailability("STANDARD");

        // Assert
        assertTrue(result.containsKey("available"), "Result should contain 'available' key");
    }

    @Test
    @DisplayName("checkAvailability result 'available' is true when service returns true")
    void checkAvailability_availableTrue_whenServiceReturnsTrue() {
        // Arrange
        when(bookingService.isRoomAvailable("VILLA")).thenReturn(true);

        // Act
        Map<String, Object> result = bookingController.checkAvailability("VILLA");

        // Assert
        assertEquals(true, result.get("available"));
    }

    @Test
    @DisplayName("checkAvailability result 'available' is false when service returns false")
    void checkAvailability_availableFalse_whenServiceReturnsFalse() {
        // Arrange
        when(bookingService.isRoomAvailable("PENTHOUSE")).thenReturn(false);

        // Act
        Map<String, Object> result = bookingController.checkAvailability("PENTHOUSE");

        // Assert
        assertEquals(false, result.get("available"));
    }

    @Test
    @DisplayName("checkAvailability result contains 'inventoryEndpoint' key")
    void checkAvailability_containsInventoryEndpointKey() {
        // Arrange
        when(bookingService.isRoomAvailable(anyString())).thenReturn(true);

        // Act
        Map<String, Object> result = bookingController.checkAvailability("SUITE");

        // Assert
        assertTrue(result.containsKey("inventoryEndpoint"),
                "Result should contain 'inventoryEndpoint' key");
    }

    @Test
    @DisplayName("checkAvailability inventoryEndpoint contains expected URL")
    void checkAvailability_inventoryEndpointContainsExpectedUrl() {
        // Arrange
        when(bookingService.isRoomAvailable(anyString())).thenReturn(true);

        // Act
        Map<String, Object> result = bookingController.checkAvailability("SUITE");

        // Assert
        String endpoint = (String) result.get("inventoryEndpoint");
        assertNotNull(endpoint);
        assertTrue(endpoint.contains("inventory-service"),
                "Inventory endpoint should reference inventory-service");
    }

    // ─── downloadReport ──────────────────────────────────────────────────────

    @Test
    @DisplayName("downloadReport returns non-null map")
    void downloadReport_returnsNonNullMap() {
        // Arrange
        when(bookingService.generateReport("2024-03")).thenReturn("Report triggered for 2024-03");

        // Act
        Map<String, Object> result = bookingController.downloadReport("2024-03");

        // Assert
        assertNotNull(result);
    }

    @Test
    @DisplayName("downloadReport result contains 'reportPath' key")
    void downloadReport_containsReportPathKey() {
        // Arrange
        when(bookingService.generateReport(anyString())).thenReturn("Report triggered");

        // Act
        Map<String, Object> result = bookingController.downloadReport("2024-03");

        // Assert
        assertTrue(result.containsKey("reportPath"), "Result should contain 'reportPath' key");
    }

    @Test
    @DisplayName("downloadReport reportPath contains the month parameter")
    void downloadReport_reportPathContainsMonth() {
        // Arrange
        when(bookingService.generateReport(anyString())).thenReturn("Report triggered");

        // Act
        Map<String, Object> result = bookingController.downloadReport("2024-03");

        // Assert
        String reportPath = (String) result.get("reportPath");
        assertNotNull(reportPath);
        assertTrue(reportPath.contains("2024-03"),
                "Report path should contain the month '2024-03'");
    }

    @Test
    @DisplayName("downloadReport result contains 'message' key")
    void downloadReport_containsMessageKey() {
        // Arrange
        when(bookingService.generateReport("2024-06")).thenReturn("Report triggered for 2024-06");

        // Act
        Map<String, Object> result = bookingController.downloadReport("2024-06");

        // Assert
        assertTrue(result.containsKey("message"), "Result should contain 'message' key");
    }

    @Test
    @DisplayName("downloadReport message matches service return value")
    void downloadReport_messageMatchesServiceReturn() {
        // Arrange
        String serviceMessage = "Report triggered for 2024-06 via http://payment-api";
        when(bookingService.generateReport("2024-06")).thenReturn(serviceMessage);

        // Act
        Map<String, Object> result = bookingController.downloadReport("2024-06");

        // Assert
        assertEquals(serviceMessage, result.get("message"));
    }

    @Test
    @DisplayName("downloadReport invokes bookingService.generateReport with correct month")
    void downloadReport_invokesServiceWithCorrectMonth() {
        // Arrange
        when(bookingService.generateReport("2024-09")).thenReturn("Report triggered");

        // Act
        bookingController.downloadReport("2024-09");

        // Assert
        verify(bookingService).generateReport("2024-09");
    }

    @Test
    @DisplayName("downloadReport reportPath ends with '_bookings.pdf'")
    void downloadReport_reportPathEndsWithBookingsPdf() {
        // Arrange
        when(bookingService.generateReport(anyString())).thenReturn("Report triggered");

        // Act
        Map<String, Object> result = bookingController.downloadReport("2024-03");

        // Assert
        String reportPath = (String) result.get("reportPath");
        assertNotNull(reportPath);
        assertTrue(reportPath.endsWith("_bookings.pdf"),
                "Report path should end with '_bookings.pdf'");
    }
}
