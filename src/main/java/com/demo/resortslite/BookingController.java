package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.data.redis.core.RedisTemplate;
import org.springframework.web.bind.annotation.*;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;

// cr-java-0065 FIX: Replaced HttpSession-based state storage with Google Cloud Memorystore
// for Redis via Spring Data Redis (RedisTemplate). Session state is now stored in a
// centralized Redis instance, enabling stateless application architecture and safe
// horizontal scaling across multiple Cloud Run / GKE instances. Any instance can read
// the shared Redis state — no server affinity required.
//
// cr-java-0067 FIX: Removed unbounded static in-memory bookingCache (HashMap) that caused
// indefinite memory growth and instance-local cache inconsistency. Booking data is now
// cached in Google Cloud Memorystore for Redis with a 1-hour TTL, ensuring consistent
// cache state across all application instances and preventing memory exhaustion.

@RestController
@RequestMapping("/api/bookings")
public class BookingController {

    @Autowired
    private BookingService bookingService;

    // cr-java-0065 FIX: RedisTemplate replaces HttpSession for distributed session state.
    // cr-java-0067 FIX: RedisTemplate also replaces the unbounded static bookingCache HashMap.
    // Backed by Google Cloud Memorystore for Redis, all instances share the same store.
    @Autowired
    private RedisTemplate<String, Object> redisTemplate;

    // cr-java-0067 FIX: The unbounded static bookingCache HashMap has been removed.
    // It was instance-local (invisible to other pods/instances), had no TTL or eviction
    // policy, and caused indefinite memory growth leading to OOM pod kills in cloud
    // environments. All booking cache operations now use Google Cloud Memorystore for
    // Redis with a 1-hour TTL via RedisTemplate (see createBooking below).

    @PostMapping("/create")
    public Map<String, Object> createBooking(
            @RequestParam String guestName,
            @RequestParam String roomType,
            @RequestParam String checkIn,
            @RequestParam String checkOut) {

        Map<String, Object> booking = bookingService.createBooking(guestName, roomType, checkIn, checkOut);

        // cr-java-0065 FIX: Booking state is now stored in Google Cloud Memorystore for Redis
        // instead of HttpSession. Keys are namespaced by bookingId so all instances can access
        // the same data. A 24-hour TTL prevents unbounded memory growth.
        String bookingId = (String) booking.get("bookingId");
        redisTemplate.opsForValue().set("session:lastBooking:" + bookingId, booking, 24, TimeUnit.HOURS);
        redisTemplate.opsForValue().set("session:guestName:" + bookingId, guestName, 24, TimeUnit.HOURS);

        // cr-java-0067 FIX: Booking data is now cached in Google Cloud Memorystore for Redis
        // with a 1-hour TTL instead of the unbounded static HashMap. This ensures:
        //   - Cache is shared across all application instances (no stale/inconsistent data)
        //   - Memory is bounded — entries expire automatically after 1 hour
        //   - No OOM risk from indefinite cache growth in long-running pods
        redisTemplate.opsForValue().set("cache:booking:" + bookingId, booking, 1, TimeUnit.HOURS);

        Map<String, Object> response = new HashMap<>();
        response.put("status", "confirmed");
        response.put("booking", booking);
        return response;
    }

    @GetMapping("/status/{bookingId}")
    public Map<String, Object> getBookingStatus(
            @PathVariable String bookingId) {

        // cr-java-0065 FIX: Guest name is now retrieved from Google Cloud Memorystore for Redis
        // instead of HttpSession. Any instance in the cluster can serve this request because
        // all instances share the same centralized Redis store — no server affinity needed.
        String lastGuest = (String) redisTemplate.opsForValue().get("session:guestName:" + bookingId);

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
