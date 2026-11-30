package com.demo.resortslite;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.ConfigureRedisAction;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

/**
 * HTTP sessions are stored in Azure Cache for Redis (connection from the spring.redis.* properties)
 * instead of in the memory of one instance.
 */
@Configuration
@EnableRedisHttpSession(maxInactiveIntervalInSeconds = 1800)
public class SessionConfig {

    // Azure Cache for Redis does not allow the CONFIG command, and the application must still
    // start when Redis cannot be reached: do not configure keyspace notifications at startup.
    @Bean
    public static ConfigureRedisAction configureRedisAction() {
        return ConfigureRedisAction.NO_OP;
    }
}
