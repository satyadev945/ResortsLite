package com.demo.resortslite;

import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

/**
 * Stores the HTTP sessions in Redis (Cloud Memorystore on GKE) instead of the JVM heap,
 * so every replica sees the same session. The controllers keep using HttpSession.
 */
@Configuration
@EnableRedisHttpSession(maxInactiveIntervalInSeconds = 1800)
public class SessionConfig {
}
