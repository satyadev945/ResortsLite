package com.demo.resortslite;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.data.redis.connection.RedisConnectionFactory;
import org.springframework.data.redis.core.RedisTemplate;
import org.springframework.data.redis.serializer.GenericJackson2JsonRedisSerializer;
import org.springframework.data.redis.serializer.StringRedisSerializer;

/**
 * cz-java-0070 FIX: Redis configuration for the distributed booking cache.
 *
 * <p>Configures a {@link RedisTemplate} with JSON serialization so that
 * {@code Map<String, Object>} booking entries are stored as human-readable JSON
 * in Amazon ElastiCache (Redis) rather than as opaque Java-serialized bytes.
 *
 * <p>Connection details are supplied via environment variables injected into the
 * EKS Pod spec (or a Kubernetes Secret / AWS Secrets Manager sidecar):
 * <ul>
 *   <li>{@code REDIS_HOST}     — ElastiCache primary endpoint (default: {@code localhost})</li>
 *   <li>{@code REDIS_PORT}     — Redis port (default: {@code 6379})</li>
 *   <li>{@code REDIS_PASSWORD} — Auth token for in-transit encryption (optional)</li>
 * </ul>
 *
 * <p>The corresponding {@code application.properties} keys are:
 * <pre>
 *   spring.redis.host=${REDIS_HOST:localhost}
 *   spring.redis.port=${REDIS_PORT:6379}
 *   spring.redis.password=${REDIS_PASSWORD:}
 * </pre>
 */
@Configuration
public class RedisConfig {

    /**
     * Provides a {@link RedisTemplate} with String keys and JSON-serialized values.
     * This bean is injected into {@link BookingController} to replace the former
     * local {@code HashMap} cache with a distributed Amazon ElastiCache (Redis) cache.
     *
     * @param connectionFactory auto-configured by Spring Boot from spring.redis.* properties
     * @return configured RedisTemplate for booking cache operations
     */
    @Bean
    public RedisTemplate<String, Object> redisTemplate(RedisConnectionFactory connectionFactory) {
        RedisTemplate<String, Object> template = new RedisTemplate<>();
        template.setConnectionFactory(connectionFactory);
        // Use String serializer for keys to keep cache keys human-readable in Redis
        template.setKeySerializer(new StringRedisSerializer());
        template.setHashKeySerializer(new StringRedisSerializer());
        // Use Jackson JSON serializer for values to store Map<String, Object> as JSON
        template.setValueSerializer(new GenericJackson2JsonRedisSerializer());
        template.setHashValueSerializer(new GenericJackson2JsonRedisSerializer());
        template.afterPropertiesSet();
        return template;
    }
}
