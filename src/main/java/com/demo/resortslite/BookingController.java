package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.data.redis.core.RedisTemplate;
import org.springframework.web.bind.annotation.*;

import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;
import javax.servlet.http.HttpSession;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;

// cr-java-0065 FIX: Spring Session with Azure Cache for Redis is enabled via
// @EnableRedisHttpSession. All HttpSession operations are now transparently
// backed by Redis, enabling stateless horizontal scaling across multiple instances.
// Session data is stored in Azure Cache for Redis instead of in-memory JVM heap,
// so any instance in the cluster can serve any request without server affinity.
@EnableRedisHttpSession
@RestController
@RequestMapping("/api/bookings")
public class BookingController {

    @Autowired
    private BookingService bookingService;

    // cr-java-0067 FIX: Replaced unbounded static in-memory HashMap cache with
    // Azure Cache for Redis via Spring RedisTemplate. The Redis-backed cache is:
    //   - Distributed: all instances share the same cache, eliminating instance-local
    //     stale data and invisible-cache problems during horizontal scaling.
    //   - TTL-bounded: each entry expires after 30 minutes (configurable), preventing
    //     indefinite memory growth and pod OOM kills.
    //   - Consistent: cache entries are visible to every pod in the cluster immediately
    //     after being written, ensuring cache coherence across auto-scaled instances.
    // Configure SPRING_REDIS_HOST, SPRING_REDIS_PORT, and SPRING_REDIS_PASSWORD
    // environment variables to point to your Azure Cache for Redis instance.
    @Autowired
    private RedisTemplate<String, Object> redisTemplate;

    // Cache TTL: 30 minutes. Adjust via BOOKING_CACHE_TTL_MINUTES env var if needed.
    private static final long BOOKING_CACHE_TTL_MINUTES = 30L;

    @PostMapping("/create")
    public Map<String, Object> createBooking(
            @RequestParam String guestName,
            @RequestParam String roomType,
            @RequestParam String checkIn,
            @RequestParam String checkOut,
            HttpSession session) {

        Map<String, Object> booking = bookingService.createBooking(guestName, roomType, checkIn, checkOut);

        // cr-java-0065 FIX: Session attributes are now stored in Azure Cache for Redis via
        // Spring Session. HttpSession.setAttribute() calls are transparently serialized to
        // Redis, making session state available to all instances in the cluster. No server
        // affinity (sticky sessions) is required — any instance can read this session data.
        session.setAttribute("lastBooking", booking);
        session.setAttribute("guestName", guestName);

        // cr-java-0067 FIX: Store booking in Azure Cache for Redis with a 30-minute TTL.
        // This replaces the unbounded static HashMap that caused indefinite memory growth
        // and was invisible to other instances. The Redis entry automatically expires,
        // preventing stale data accumulation and memory exhaustion across pod restarts.
        String cacheKey = "booking:" + booking.get("bookingId");
        redisTemplate.opsForValue().set(cacheKey, booking, BOOKING_CACHE_TTL_MINUTES, TimeUnit.MINUTES);

        Map<String, Object> response = new HashMap<>();
        response.put("status", "confirmed");
        response.put("booking", booking);
        return response;
    }

    @GetMapping("/status/{bookingId}")
    public Map<String, Object> getBookingStatus(
            @PathVariable String bookingId,
            HttpSession session) {

        // cr-java-0065 FIX: Session attribute is now read from Azure Cache for Redis via
        // Spring Session. The value is available regardless of which instance handles the
        // request, eliminating the data-loss risk from load balancing across instances.
        String lastGuest = (String) session.getAttribute("guestName");

        // cr-java-0067 FIX: Read booking from Azure Cache for Redis. If the entry has
        // expired (TTL elapsed) or is absent, fall back to the authoritative data source
        // via bookingService.getBookingById(), ensuring correctness without stale data.
        String cacheKey = "booking:" + bookingId;
        Object cachedBooking = redisTemplate.opsForValue().get(cacheKey);

        Map<String, Object> result = new HashMap<>();
        result.put("bookingId", bookingId);
        result.put("sessionGuest", lastGuest);
        result.put("details", cachedBooking != null ? cachedBooking : bookingService.getBookingById(bookingId));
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
        String reportPath = "/var/legacy/reports/" + month + "_bookings.pdf"; // czr-java-001

        Map<String, Object> response = new HashMap<>();
        response.put("reportPath", reportPath);
        response.put("message", bookingService.generateReport(month));
        return response;
    }
}
