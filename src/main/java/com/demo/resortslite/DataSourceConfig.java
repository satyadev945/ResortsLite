package com.demo.resortslite;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Primary;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.secretsmanager.SecretsManagerClient;
import software.amazon.awssdk.services.secretsmanager.model.GetSecretValueRequest;
import software.amazon.awssdk.services.secretsmanager.model.GetSecretValueResponse;

import javax.sql.DataSource;

/**
 * cr-java-0069 FIX: DataSource configuration that retrieves database credentials
 * from AWS Secrets Manager at application startup.
 *
 * <p>Hardcoded DB_USER ("admin") and DB_PASS ("Resort$Pass#2019!") that were
 * previously embedded in BookingService.java (lines 22–23) have been eliminated.
 * Credentials are now fetched securely from AWS Secrets Manager using the secret
 * name configured via the {@code aws.db.secret.name} property or the
 * {@code DB_SECRET_NAME} environment variable.</p>
 *
 * <p>The secret stored in AWS Secrets Manager must be a JSON object with the
 * following keys:
 * <pre>
 * {
 *   "username": "&lt;db-username&gt;",
 *   "password": "&lt;db-password&gt;"
 * }
 * </pre>
 * </p>
 *
 * <p>Required environment variables / properties:
 * <ul>
 *   <li>{@code DB_SECRET_NAME} / {@code aws.db.secret.name} — AWS Secrets Manager secret name</li>
 *   <li>{@code AWS_REGION} / {@code aws.region} — AWS region (default: us-east-1)</li>
 *   <li>{@code DB_URL} / {@code spring.datasource.url} — JDBC connection URL</li>
 * </ul>
 * </p>
 */
@Configuration
public class DataSourceConfig {

    private static final Logger log = LoggerFactory.getLogger(DataSourceConfig.class);

    /** AWS Secrets Manager secret name that holds the DB credentials JSON. */
    @Value("${aws.db.secret.name:${DB_SECRET_NAME:resortslite/db/credentials}}")
    private String dbSecretName;

    /** AWS region used to build the SecretsManagerClient. */
    @Value("${aws.region:${AWS_REGION:us-east-1}}")
    private String awsRegion;

    /** JDBC URL — externalised; no credentials embedded. */
    @Value("${spring.datasource.url}")
    private String jdbcUrl;

    /** JDBC driver class name. */
    @Value("${spring.datasource.driver-class-name:oracle.jdbc.OracleDriver}")
    private String driverClassName;

    /**
     * Builds a HikariCP {@link DataSource} whose username and password are
     * retrieved from AWS Secrets Manager rather than hard-coded in source.
     *
     * @return fully configured {@link DataSource}
     */
    @Bean
    @Primary
    public DataSource dataSource() {
        log.info("Fetching database credentials from AWS Secrets Manager: secret={}, region={}",
                dbSecretName, awsRegion);

        DbCredentials credentials = fetchCredentialsFromSecretsManager();

        HikariConfig config = new HikariConfig();
        config.setJdbcUrl(jdbcUrl);
        config.setUsername(credentials.username());
        config.setPassword(credentials.password());
        config.setDriverClassName(driverClassName);
        config.setMaximumPoolSize(10);
        config.setMinimumIdle(2);
        config.setConnectionTimeout(30_000);
        config.setIdleTimeout(600_000);
        config.setMaxLifetime(1_800_000);
        config.setPoolName("ResortsLitePool");

        log.info("DataSource configured via AWS Secrets Manager (credentials NOT logged).");
        return new HikariDataSource(config);
    }

    /**
     * Retrieves the database credentials JSON from AWS Secrets Manager and
     * parses the {@code username} and {@code password} fields.
     *
     * @return {@link DbCredentials} record containing username and password
     * @throws RuntimeException if the secret cannot be retrieved or parsed
     */
    private DbCredentials fetchCredentialsFromSecretsManager() {
        try (SecretsManagerClient client = SecretsManagerClient.builder()
                .region(Region.of(awsRegion))
                .build()) {

            GetSecretValueRequest request = GetSecretValueRequest.builder()
                    .secretId(dbSecretName)
                    .build();

            GetSecretValueResponse response = client.getSecretValue(request);
            String secretJson = response.secretString();

            ObjectMapper mapper = new ObjectMapper();
            JsonNode node = mapper.readTree(secretJson);

            String username = node.get("username").asText();
            String password = node.get("password").asText();

            log.info("Successfully retrieved database credentials from AWS Secrets Manager.");
            return new DbCredentials(username, password);

        } catch (Exception e) {
            throw new RuntimeException(
                    "Failed to retrieve database credentials from AWS Secrets Manager. "
                    + "Secret name: " + dbSecretName + ", Region: " + awsRegion, e);
        }
    }

    /**
     * Immutable value object holding the database username and password
     * retrieved from AWS Secrets Manager.
     */
    private static final class DbCredentials {
        private final String username;
        private final String password;

        DbCredentials(String username, String password) {
            this.username = username;
            this.password = password;
        }

        String username() { return username; }
        String password() { return password; }
    }
}
