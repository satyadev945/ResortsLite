package com.demo.resortslite;

import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Integration / smoke tests for {@link ResortsLiteApplication}.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.NONE)
@ActiveProfiles("test")
class ResortsLiteApplicationTest {

    @Test
    void contextLoads() {
        // Verifies that the Spring application context starts without errors
    }

    @Test
    void mainMethod_doesNotThrow() {
        // Verify that calling main with empty args does not throw
        assertDoesNotThrow(() -> ResortsLiteApplication.main(new String[]{}));
    }
}
