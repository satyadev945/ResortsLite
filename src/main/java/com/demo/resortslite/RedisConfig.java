package com.demo.resortslite;

import org.springframework.cache.annotation.EnableCaching;
import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

/**
 * Externalizes the HTTP session and the booking cache to Redis (e.g. Amazon ElastiCache),
 * so that every replica of the application shares them. The connection comes from
 * REDIS_HOST, REDIS_PORT and REDIS_PASSWORD (see application.properties).
 */
@Configuration
@EnableCaching
@EnableRedisHttpSession(maxInactiveIntervalInSeconds = 1800)
public class RedisConfig {
}
