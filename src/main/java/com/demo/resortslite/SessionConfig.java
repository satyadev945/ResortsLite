package com.demo.resortslite;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.ConfigureRedisAction;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

/**
 * HTTP sessions are stored in Amazon ElastiCache for Redis through Spring Session.
 * The connection (ELASTICACHE_ENDPOINT) is configured in application.properties.
 */
@Configuration
@EnableRedisHttpSession(maxInactiveIntervalInSeconds = 1800)
public class SessionConfig {

    // ElastiCache does not allow the CONFIG command; this also keeps the application
    // starting when Redis cannot be reached at startup.
    @Bean
    public static ConfigureRedisAction configureRedisAction() {
        return ConfigureRedisAction.NO_OP;
    }
}
