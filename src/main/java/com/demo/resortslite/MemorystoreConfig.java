package com.demo.resortslite;

import org.springframework.cache.annotation.EnableCaching;
import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

/**
 * Shared state for all replicas: HTTP sessions and the booking cache live in
 * Memorystore for Redis (host and port from REDIS_HOST / REDIS_PORT).
 */
@Configuration
@EnableCaching
@EnableRedisHttpSession(maxInactiveIntervalInSeconds = 1800)
public class MemorystoreConfig {
}
