package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.s3.S3Client;

/**
 * AWS configuration — provides an S3Client bean used by ReportService
 * to replace hardcoded local file-system paths with Amazon S3 object storage.
 * (cr-java-0061: Tests bound to local file paths)
 */
@Configuration
public class AwsConfig {

    @Value("${aws.region:${AWS_REGION:us-east-1}}")
    private String awsRegion;

    /**
     * Creates an S3Client bean configured for the target AWS region.
     * Region is resolved from the {@code aws.region} property or the
     * {@code AWS_REGION} environment variable (default: us-east-1).
     *
     * @return configured {@link S3Client} instance
     */
    @Bean
    public S3Client s3Client() {
        return S3Client.builder()
                .region(Region.of(awsRegion))
                .build();
    }
}
