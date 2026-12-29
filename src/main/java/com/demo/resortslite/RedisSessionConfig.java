package com.demo.resortslite;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.ConfigureRedisAction;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

/**
 * HttpSession state is kept in Redis (Azure Cache for Redis on AKS) through Spring Session,
 * so it survives pod restarts and is shared by every replica.
 * Connection settings come from REDIS_HOST, REDIS_PORT, REDIS_PASSWORD and REDIS_SSL
 * (see spring.redis.* in application.properties).
 */
@Configuration
@EnableRedisHttpSession(maxInactiveIntervalInSeconds = 1800)
public class RedisSessionConfig {

    // Managed Redis services (Azure Cache for Redis) disable the CONFIG command
    @Bean
    public static ConfigureRedisAction configureRedisAction() {
        return ConfigureRedisAction.NO_OP;
    }
}
