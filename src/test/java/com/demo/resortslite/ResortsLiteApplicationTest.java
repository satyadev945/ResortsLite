package com.demo.resortslite;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

@DisplayName("ResortsLiteApplication Tests")
class ResortsLiteApplicationTest {

    // ─── Class instantiation ─────────────────────────────────────────────────

    @Test
    @DisplayName("ResortsLiteApplication can be instantiated")
    void constructor_createsNonNullInstance() {
        // Arrange & Act
        ResortsLiteApplication app = new ResortsLiteApplication();

        // Assert
        assertNotNull(app);
    }

    @Test
    @DisplayName("ResortsLiteApplication class is annotated with @SpringBootApplication")
    void class_isAnnotatedWithSpringBootApplication() {
        // Arrange & Act
        boolean hasAnnotation = ResortsLiteApplication.class
                .isAnnotationPresent(org.springframework.boot.autoconfigure.SpringBootApplication.class);

        // Assert
        assertTrue(hasAnnotation,
                "ResortsLiteApplication should be annotated with @SpringBootApplication");
    }

    @Test
    @DisplayName("ResortsLiteApplication class is in the correct package")
    void class_isInCorrectPackage() {
        // Arrange & Act
        String packageName = ResortsLiteApplication.class.getPackageName();

        // Assert
        assertEquals("com.demo.resortslite", packageName);
    }

    @Test
    @DisplayName("ResortsLiteApplication has a main method")
    void class_hasMainMethod() {
        // Arrange & Act & Assert
        assertDoesNotThrow(() -> {
            java.lang.reflect.Method mainMethod =
                    ResortsLiteApplication.class.getMethod("main", String[].class);
            assertNotNull(mainMethod);
        });
    }

    @Test
    @DisplayName("ResortsLiteApplication main method is public and static")
    void mainMethod_isPublicAndStatic() throws NoSuchMethodException {
        // Arrange
        java.lang.reflect.Method mainMethod =
                ResortsLiteApplication.class.getMethod("main", String[].class);

        // Act & Assert
        assertTrue(java.lang.reflect.Modifier.isPublic(mainMethod.getModifiers()),
                "main method should be public");
        assertTrue(java.lang.reflect.Modifier.isStatic(mainMethod.getModifiers()),
                "main method should be static");
    }
}
