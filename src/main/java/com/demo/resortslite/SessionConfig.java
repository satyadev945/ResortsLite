package com.demo.resortslite;

// cz-java-0063: Spring Session Redis configuration — externalises HttpSession storage
// from in-memory (per-instance) to Amazon ElastiCache for Redis, enabling safe horizontal
// scaling and container restarts on EKS without session loss.
import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

/**
 * Activates Spring Session backed by Redis (Amazon ElastiCache).
 *
 * <p>With {@code @EnableRedisHttpSession} in place, every {@code HttpSession} obtained
 * inside a Spring MVC controller is transparently stored in Redis rather than in the
 * JVM heap.  No changes to controller code are required — the {@code HttpSession} API
 * remains identical.
 *
 * <p>Connection details are supplied via environment variables injected into the EKS
 * Pod spec (or a Kubernetes Secret / AWS Secrets Manager sidecar):
 * <ul>
 *   <li>{@code REDIS_HOST}  — ElastiCache primary endpoint (default: {@code localhost})</li>
 *   <li>{@code REDIS_PORT}  — Redis port (default: {@code 6379})</li>
 *   <li>{@code REDIS_PASSWORD} — Auth token for in-transit encryption (optional)</li>
 * </ul>
 *
 * <p>The corresponding {@code application.properties} keys are:
 * <pre>
 *   spring.redis.host=${REDIS_HOST:localhost}
 *   spring.redis.port=${REDIS_PORT:6379}
 *   spring.redis.password=${REDIS_PASSWORD:}
 *   spring.session.store-type=redis
 *   spring.session.redis.flush-mode=on_save
 *   spring.session.redis.namespace=spring:session
 * </pre>
 */
@Configuration
@EnableRedisHttpSession
public class SessionConfig {
    // No additional beans required — Spring Boot auto-configures the Lettuce
    // connection factory from the spring.redis.* properties above.
}
