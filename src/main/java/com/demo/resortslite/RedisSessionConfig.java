package com.demo.resortslite;

import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

/**
 * cr-java-0065 FIX: Redis-backed HTTP Session Configuration
 *
 * Activates Spring Session with Amazon ElastiCache for Redis as the session store.
 * The @EnableRedisHttpSession annotation replaces the default in-memory HttpSession
 * implementation with a Redis-backed implementation. All HttpSession.setAttribute /
 * getAttribute calls in the application are transparently intercepted and routed to
 * the shared ElastiCache Redis cluster.
 *
 * Benefits for AWS cloud deployment:
 * - Stateless application instances: no session affinity (sticky sessions) required on ALB
 * - Horizontal scaling: any EC2 instance can serve any request — session data is in Redis
 * - Auto-scaling: new instances immediately share session state from ElastiCache
 * - Failover resilience: instance termination does not cause session data loss
 * - Session TTL: maxInactiveIntervalInSeconds controls Redis key expiry (default 1800s)
 *
 * Required configuration in application.properties:
 *   spring.redis.host  — ElastiCache primary endpoint
 *   spring.redis.port  — ElastiCache port (default 6379)
 *   spring.redis.ssl   — true for in-transit encryption (recommended for production)
 *
 * Required Maven dependency (pom.xml):
 *   spring-session-data-redis + spring-boot-starter-data-redis
 */
@Configuration
@EnableRedisHttpSession(maxInactiveIntervalInSeconds = 1800)
public class RedisSessionConfig {
    // Spring Session auto-configures the RedisConnectionFactory from
    // spring.redis.* properties. No additional bean definitions are required
    // when spring-boot-starter-data-redis is on the classpath.
}
