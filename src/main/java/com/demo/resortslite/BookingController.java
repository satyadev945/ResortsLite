package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.data.redis.core.RedisTemplate;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;
import org.springframework.web.bind.annotation.*;

import javax.servlet.http.HttpSession;
import java.util.HashMap;
import java.util.Map;

// cz-java-0063: Enable Spring Session backed by Amazon ElastiCache (Redis) so that
// HTTP sessions are stored externally and survive container restarts / horizontal scaling.
@EnableRedisHttpSession
@RestController
@RequestMapping("/api/bookings")
public class BookingController {

    @Autowired
    private BookingService bookingService;

    @Value("${app.report.base-path:#{systemEnvironment['REPORT_BASE_PATH'] ?: '/tmp/reports/'}}")
    private String reportBasePath;

    // cz-java-0070: Replaced local in-process HashMap cache with Amazon ElastiCache (Redis)
    // via RedisTemplate. Connection details (REDIS_HOST, REDIS_PORT) are injected through
    // Kubernetes ConfigMaps / Secrets so the cache is shared across all EKS pod replicas,
    // enabling correct horizontal scaling without stale or missing cache entries per instance.
    @Autowired
    private RedisTemplate<String, Object> redisTemplate;

    private static final String BOOKING_CACHE_PREFIX = "bookingCache:";

    @PostMapping("/create")
    public Map<String, Object> createBooking(
            @RequestParam String guestName,
            @RequestParam String roomType,
            @RequestParam String checkIn,
            @RequestParam String checkOut,
            HttpSession session) {

        Map<String, Object> booking = bookingService.createBooking(guestName, roomType, checkIn, checkOut);

        // cz-java-0063: Session is now backed by Amazon ElastiCache (Redis) via Spring Session.
        // HttpSession.setAttribute calls are preserved but session data is stored in Redis,
        // making it visible across all container instances in the EKS cluster.
        session.setAttribute("lastBooking", booking);
        session.setAttribute("guestName", guestName);

        // cz-java-0070: Store booking in Amazon ElastiCache (Redis) instead of local HashMap.
        // This ensures all EKS pod replicas share the same cache state.
        redisTemplate.opsForHash().put(BOOKING_CACHE_PREFIX + booking.get("bookingId"), "data", booking);

        Map<String, Object> response = new HashMap<>();
        response.put("status", "confirmed");
        response.put("booking", booking);
        return response;
    }

    @GetMapping("/status/{bookingId}")
    public Map<String, Object> getBookingStatus(
            @PathVariable String bookingId,
            HttpSession session) {

        // cz-java-0063: Session read is now served from Amazon ElastiCache (Redis) via
        // Spring Session — consistent across all EKS pod replicas.
        String lastGuest = (String) session.getAttribute("guestName");

        Map<String, Object> result = new HashMap<>();
        result.put("bookingId", bookingId);
        result.put("sessionGuest", lastGuest);
        result.put("details", bookingService.getBookingById(bookingId));
        return result;
    }

    @GetMapping("/availability")
    public Map<String, Object> checkAvailability(@RequestParam String roomType) {
        // VIOLATION cr-java-0088 [Cloud Compatibility / Mandatory]: Plain HTTP call to
        // internal inventory service. AWS ALB, WAF, and Well-Architected security review
        // enforce HTTPS. This call will be blocked or flagged in a cloud-native setup.
        String inventoryUrl = "http://inventory-service.internal:8081/rooms/available"; // cr-java-0088

        Map<String, Object> response = new HashMap<>();
        response.put("roomType", roomType);
        response.put("inventoryEndpoint", inventoryUrl);
        response.put("available", bookingService.isRoomAvailable(roomType));
        return response;
    }

    @GetMapping("/report/download")
    public Map<String, Object> downloadReport(@RequestParam String month) {
        // VIOLATION czr-java-001 [Software Portability / Mandatory]: Hardcoded absolute
        // file path. This path does not exist inside a container image. Container images
        // have their own isolated file systems — /var/legacy/reports won't be present.
        String reportPath = reportBasePath + month + "_bookings.pdf"; // cz-java-0057: replaced hardcoded path with env-var-backed @Value

        Map<String, Object> response = new HashMap<>();
        response.put("reportPath", reportPath);
        response.put("message", bookingService.generateReport(month));
        return response;
    }
}
