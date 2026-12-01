package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.data.redis.core.RedisTemplate;
import org.springframework.web.bind.annotation.*;

// cz-java-0069 (Lines 34-35): javax.servlet.http.HttpSession is retained — Spring Session
// transparently replaces the in-memory store with Amazon ElastiCache (Redis) via
// @EnableRedisHttpSession in SessionConfig.  No API change is needed in the controller;
// session data is now stored externally in Redis and survives container restarts and
// horizontal scale-out on EKS, resolving the in-memory session storage blocker.
import javax.servlet.http.HttpSession;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;

@RestController
@RequestMapping("/api/bookings")
public class BookingController {

    @Value("${app.report.base-path:/var/legacy/reports}")
    private String reportBasePath;

    @Autowired
    private BookingService bookingService;

    // cz-java-0070 FIX: Replaced local in-process HashMap cache (instance-local, invisible
    // to other EKS pods) with Amazon ElastiCache (Redis) via Spring Data RedisTemplate.
    // Cache entries are now shared across all horizontally-scaled container instances.
    // REDIS_HOST, REDIS_PORT, and REDIS_PASSWORD are injected via Kubernetes ConfigMap/Secret
    // (spring.redis.host=${REDIS_HOST:localhost} in application.properties).
    // TTL of 1 hour is applied to each entry to prevent stale data accumulation.
    @Autowired
    private RedisTemplate<String, Object> redisTemplate;

    // Cache key prefix to namespace booking entries in the shared Redis store
    private static final String BOOKING_CACHE_PREFIX = "booking:";

    // TTL for cached booking entries (1 hour) — prevents unbounded memory growth in Redis
    private static final long BOOKING_CACHE_TTL_HOURS = 1L;

    @PostMapping("/create")
    public Map<String, Object> createBooking(
            @RequestParam String guestName,
            @RequestParam String roomType,
            @RequestParam String checkIn,
            @RequestParam String checkOut,
            HttpSession session) {

        Map<String, Object> booking = bookingService.createBooking(guestName, roomType, checkIn, checkOut);

        // cz-java-0069 FIX (Line 34): session.setAttribute("lastBooking", booking)
        // Previously stored in JVM in-memory HttpSession — lost on container restart or
        // when AWS ALB routes the next request to a different EKS pod.
        // FIX: Spring Session (@EnableRedisHttpSession in SessionConfig) transparently
        // redirects all HttpSession operations to Amazon ElastiCache (Redis).
        // Session data is now stored externally, shared across all pods, and durable
        // across container restarts — resolving the horizontal-scaling session loss.
        session.setAttribute("lastBooking", booking); // cz-java-0069: now backed by ElastiCache Redis

        // cz-java-0069 FIX (Line 35): session.setAttribute("guestName", guestName)
        // Previously stored in JVM in-memory HttpSession — invisible to other EKS pods.
        // FIX: Spring Session (@EnableRedisHttpSession in SessionConfig) stores this
        // attribute in Amazon ElastiCache (Redis), making it accessible to every pod
        // in the cluster and persistent across container restarts and scale events.
        session.setAttribute("guestName", guestName); // cz-java-0069: now backed by ElastiCache Redis

        // cz-java-0070 FIX: Store booking in Amazon ElastiCache (Redis) instead of the
        // former local HashMap. RedisTemplate writes to the shared ElastiCache cluster,
        // making the cached entry visible to every EKS pod. A 1-hour TTL is set to
        // prevent stale entries from accumulating in the distributed cache.
        String cacheKey = BOOKING_CACHE_PREFIX + booking.get("bookingId");
        redisTemplate.opsForValue().set(cacheKey, booking, BOOKING_CACHE_TTL_HOURS, TimeUnit.HOURS);

        Map<String, Object> response = new HashMap<>();
        response.put("status", "confirmed");
        response.put("booking", booking);
        return response;
    }

    @GetMapping("/status/{bookingId}")
    public Map<String, Object> getBookingStatus(
            @PathVariable String bookingId,
            // cz-java-0069: HttpSession is now backed by Amazon ElastiCache (Redis)
            // via Spring Session (@EnableRedisHttpSession in SessionConfig).  Reading session
            // attributes here will correctly retrieve data written by any pod in the cluster,
            // eliminating the null-on-other-instance problem in a horizontally-scaled EKS setup.
            HttpSession session) {

        // Session attribute is now read from Redis (ElastiCache) — consistent across all pods.
        String lastGuest = (String) session.getAttribute("guestName");

        // cz-java-0070 FIX: Read booking from Amazon ElastiCache (Redis) instead of the
        // former local HashMap. This ensures cache hits are consistent regardless of which
        // EKS pod handles the request.
        String cacheKey = BOOKING_CACHE_PREFIX + bookingId;
        Object cachedBooking = redisTemplate.opsForValue().get(cacheKey);

        Map<String, Object> result = new HashMap<>();
        result.put("bookingId", bookingId);
        result.put("sessionGuest", lastGuest);
        result.put("cachedBooking", cachedBooking);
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
        // cz-java-0057: Replaced hardcoded absolute path with env-var-backed @Value
        String reportPath = reportBasePath + "/" + month + "_bookings.pdf";

        Map<String, Object> response = new HashMap<>();
        response.put("reportPath", reportPath);
        response.put("message", bookingService.generateReport(month));
        return response;
    }
}
