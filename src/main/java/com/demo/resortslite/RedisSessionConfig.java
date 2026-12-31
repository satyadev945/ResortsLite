package com.demo.resortslite;

import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

/**
 * Stores HttpSession data in Redis so that sessions survive pod restarts and are shared by all
 * replicas. The connection comes from the environment (REDIS_HOST, REDIS_PORT, REDIS_PASSWORD,
 * REDIS_SSL), mapped in application.properties.
 */
@Configuration
@EnableRedisHttpSession(maxInactiveIntervalInSeconds = 1800)
public class RedisSessionConfig {
}
