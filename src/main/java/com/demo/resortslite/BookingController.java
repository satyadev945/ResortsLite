package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.data.redis.core.RedisTemplate;
import org.springframework.web.bind.annotation.*;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;

// cr-java-0065 FIX: Replaced javax.servlet.http.HttpSession with Spring Session backed by
// Amazon ElastiCache for Redis. Session data is now stored in a centralized Redis cluster,
// enabling stateless application instances that support horizontal scaling, AWS ALB
// load balancing, and auto-scaling without session affinity (sticky sessions).
// Spring Session transparently intercepts HttpSession calls and delegates to Redis,
// so all instances share the same session store — no data loss on failover or scale-out.

// cr-java-0067 FIX: Replaced unbounded static HashMap bookingCache with Amazon ElastiCache
// for Redis via Spring's RedisTemplate. The static in-memory cache was instance-local,
// invisible to other EC2 instances, and grew without bound causing OOM pod kills.
// Redis provides a centralized, TTL-controlled cache shared across all application instances.

@RestController
@RequestMapping("/api/bookings")
public class BookingController {

    @Autowired
    private BookingService bookingService;

    // cr-java-0067 FIX: Replaced unbounded static HashMap with RedisTemplate backed by
    // Amazon ElastiCache for Redis. Cache entries are stored with a 30-minute TTL to
    // prevent indefinite memory growth, ensure stale data expiry, and share cache state
    // across all EC2 instances behind the AWS ALB — eliminating instance-local cache silos.
    @Autowired
    private RedisTemplate<String, Object> redisTemplate;

    private static final String BOOKING_CACHE_PREFIX = "booking:";
    private static final long BOOKING_CACHE_TTL_MINUTES = 30;

    @PostMapping("/create")
    public Map<String, Object> createBooking(
            @RequestParam String guestName,
            @RequestParam String roomType,
            @RequestParam String checkIn,
            @RequestParam String checkOut,
            // cr-java-0065 FIX: HttpSession is now transparently backed by Amazon ElastiCache
            // for Redis via Spring Session. The @EnableRedisHttpSession annotation on
            // RedisSessionConfig activates the Redis session repository. All setAttribute /
            // getAttribute calls are intercepted and routed to the shared Redis cluster,
            // making session state visible to every application instance behind the AWS ALB.
            javax.servlet.http.HttpSession session) {

        Map<String, Object> booking = bookingService.createBooking(guestName, roomType, checkIn, checkOut);

        // cr-java-0065 FIX: session.setAttribute now writes to Amazon ElastiCache for Redis
        // (not local JVM memory) because Spring Session has replaced the default in-memory
        // HttpSession implementation with a Redis-backed one. Any EC2 instance that receives
        // a subsequent request with the same session ID will read the same data from Redis.
        session.setAttribute("lastBooking", booking);
        session.setAttribute("guestName", guestName);

        // cr-java-0067 FIX: Cache booking in Amazon ElastiCache for Redis with a 30-minute TTL.
        // Using RedisTemplate.opsForValue().set() with TimeUnit.MINUTES ensures:
        //   - Controlled expiration: entries automatically expire after 30 minutes (no unbounded growth)
        //   - Cross-instance visibility: all EC2 instances share the same ElastiCache cluster
        //   - Stale data prevention: TTL guarantees cache entries are refreshed periodically
        //   - OOM prevention: Redis memory limits and eviction policies (e.g., allkeys-lru) apply
        String cacheKey = BOOKING_CACHE_PREFIX + booking.get("bookingId");
        redisTemplate.opsForValue().set(cacheKey, booking, BOOKING_CACHE_TTL_MINUTES, TimeUnit.MINUTES);

        Map<String, Object> response = new HashMap<>();
        response.put("status", "confirmed");
        response.put("booking", booking);
        return response;
    }

    @GetMapping("/status/{bookingId}")
    public Map<String, Object> getBookingStatus(
            @PathVariable String bookingId,
            // cr-java-0065 FIX: HttpSession is Redis-backed via Spring Session — reading
            // session attributes here retrieves data from the shared ElastiCache cluster,
            // not from instance-local memory. Works correctly across all cluster nodes.
            javax.servlet.http.HttpSession session) {

        // cr-java-0065 FIX: getAttribute now reads from Amazon ElastiCache for Redis via
        // Spring Session. The value is consistent regardless of which EC2 instance handles
        // this request, eliminating the null-on-other-instance problem.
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
        String reportPath = "/var/legacy/reports/" + month + "_bookings.pdf"; // czr-java-001

        Map<String, Object> response = new HashMap<>();
        response.put("reportPath", reportPath);
        response.put("message", bookingService.generateReport(month));
        return response;
    }
}
