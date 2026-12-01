package com.demo.resortslite.entity;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.DisplayName;

import static org.junit.jupiter.api.Assertions.*;

@DisplayName("Doctor Entity Tests")
class DoctorTest {

    private Doctor doctor;

    @BeforeEach
    void setUp() {
        doctor = new Doctor();
    }

    // ─── Constructor Tests ───────────────────────────────────────────────────

    @Test
    @DisplayName("Default constructor creates non-null Doctor instance")
    void defaultConstructor_createsNonNullInstance() {
        // Arrange & Act
        Doctor d = new Doctor();

        // Assert
        assertNotNull(d);
    }

    @Test
    @DisplayName("Default constructor initialises all fields to null")
    void defaultConstructor_allFieldsAreNull() {
        // Arrange & Act
        Doctor d = new Doctor();

        // Assert
        assertNull(d.getDocId());
        assertNull(d.getDocName());
        assertNull(d.getSpecialization());
        assertNull(d.getIncome());
    }

    // ─── setDocId / getDocId ─────────────────────────────────────────────────

    @Test
    @DisplayName("setDocId stores and getDocId retrieves the same value")
    void setDocId_getDocId_roundTrip() {
        // Arrange
        Integer expectedId = 101;

        // Act
        doctor.setDocId(expectedId);

        // Assert
        assertEquals(expectedId, doctor.getDocId());
    }

    @Test
    @DisplayName("setDocId with null clears the docId field")
    void setDocId_null_clearsField() {
        // Arrange
        doctor.setDocId(42);

        // Act
        doctor.setDocId(null);

        // Assert
        assertNull(doctor.getDocId());
    }

    @Test
    @DisplayName("setDocId with zero stores zero correctly")
    void setDocId_zero_storesZero() {
        // Arrange & Act
        doctor.setDocId(0);

        // Assert
        assertEquals(0, doctor.getDocId());
    }

    @Test
    @DisplayName("setDocId with negative value stores negative correctly")
    void setDocId_negativeValue_storesNegative() {
        // Arrange & Act
        doctor.setDocId(-5);

        // Assert
        assertEquals(-5, doctor.getDocId());
    }

    @Test
    @DisplayName("setDocId with large value stores correctly")
    void setDocId_largeValue_storesCorrectly() {
        // Arrange & Act
        doctor.setDocId(Integer.MAX_VALUE);

        // Assert
        assertEquals(Integer.MAX_VALUE, doctor.getDocId());
    }

    // ─── setDocName / getDocName ─────────────────────────────────────────────

    @Test
    @DisplayName("setDocName stores and getDocName retrieves the same value")
    void setDocName_getDocName_roundTrip() {
        // Arrange
        String expectedName = "Dr. Alice Smith";

        // Act
        doctor.setDocName(expectedName);

        // Assert
        assertEquals(expectedName, doctor.getDocName());
    }

    @Test
    @DisplayName("setDocName with null clears the docName field")
    void setDocName_null_clearsField() {
        // Arrange
        doctor.setDocName("Dr. Bob");

        // Act
        doctor.setDocName(null);

        // Assert
        assertNull(doctor.getDocName());
    }

    @Test
    @DisplayName("setDocName with empty string stores empty string")
    void setDocName_emptyString_storesEmpty() {
        // Arrange & Act
        doctor.setDocName("");

        // Assert
        assertEquals("", doctor.getDocName());
    }

    @Test
    @DisplayName("setDocName with whitespace-only string stores whitespace")
    void setDocName_whitespaceOnly_storesWhitespace() {
        // Arrange & Act
        doctor.setDocName("   ");

        // Assert
        assertEquals("   ", doctor.getDocName());
    }

    @Test
    @DisplayName("setDocName with 25-character string (column max) stores correctly")
    void setDocName_maxLength25_storesCorrectly() {
        // Arrange
        String maxName = "A".repeat(25);

        // Act
        doctor.setDocName(maxName);

        // Assert
        assertEquals(maxName, doctor.getDocName());
    }

    // ─── setSpecialization / getSpecialization ───────────────────────────────

    @Test
    @DisplayName("setSpecialization stores and getSpecialization retrieves the same value")
    void setSpecialization_getSpecialization_roundTrip() {
        // Arrange
        String expected = "Cardiology";

        // Act
        doctor.setSpecialization(expected);

        // Assert
        assertEquals(expected, doctor.getSpecialization());
    }

    @Test
    @DisplayName("setSpecialization with null clears the specialization field")
    void setSpecialization_null_clearsField() {
        // Arrange
        doctor.setSpecialization("Neurology");

        // Act
        doctor.setSpecialization(null);

        // Assert
        assertNull(doctor.getSpecialization());
    }

    @Test
    @DisplayName("setSpecialization with empty string stores empty string")
    void setSpecialization_emptyString_storesEmpty() {
        // Arrange & Act
        doctor.setSpecialization("");

        // Assert
        assertEquals("", doctor.getSpecialization());
    }

    @Test
    @DisplayName("setSpecialization with 20-character string (column max) stores correctly")
    void setSpecialization_maxLength20_storesCorrectly() {
        // Arrange
        String maxSpec = "B".repeat(20);

        // Act
        doctor.setSpecialization(maxSpec);

        // Assert
        assertEquals(maxSpec, doctor.getSpecialization());
    }

    // ─── setIncome / getIncome ───────────────────────────────────────────────

    @Test
    @DisplayName("setIncome stores and getIncome retrieves the same value")
    void setIncome_getIncome_roundTrip() {
        // Arrange
        Double expectedIncome = 95000.50;

        // Act
        doctor.setIncome(expectedIncome);

        // Assert
        assertEquals(expectedIncome, doctor.getIncome());
    }

    @Test
    @DisplayName("setIncome with null clears the income field")
    void setIncome_null_clearsField() {
        // Arrange
        doctor.setIncome(50000.0);

        // Act
        doctor.setIncome(null);

        // Assert
        assertNull(doctor.getIncome());
    }

    @Test
    @DisplayName("setIncome with zero stores zero correctly")
    void setIncome_zero_storesZero() {
        // Arrange & Act
        doctor.setIncome(0.0);

        // Assert
        assertEquals(0.0, doctor.getIncome());
    }

    @Test
    @DisplayName("setIncome with negative value stores negative correctly")
    void setIncome_negativeValue_storesNegative() {
        // Arrange & Act
        doctor.setIncome(-1000.0);

        // Assert
        assertEquals(-1000.0, doctor.getIncome());
    }

    @Test
    @DisplayName("setIncome with very large value stores correctly")
    void setIncome_largeValue_storesCorrectly() {
        // Arrange & Act
        doctor.setIncome(Double.MAX_VALUE);

        // Assert
        assertEquals(Double.MAX_VALUE, doctor.getIncome());
    }

    // ─── Multiple field interactions ─────────────────────────────────────────

    @Test
    @DisplayName("All fields can be set and retrieved independently")
    void allFields_setAndGet_independently() {
        // Arrange
        Integer id = 203;
        String name = "Dr. Carol White";
        String spec = "Orthopedics";
        Double income = 120000.0;

        // Act
        doctor.setDocId(id);
        doctor.setDocName(name);
        doctor.setSpecialization(spec);
        doctor.setIncome(income);

        // Assert
        assertEquals(id, doctor.getDocId());
        assertEquals(name, doctor.getDocName());
        assertEquals(spec, doctor.getSpecialization());
        assertEquals(income, doctor.getIncome());
    }

    @Test
    @DisplayName("Overwriting a field replaces the previous value")
    void setField_overwrite_replacesValue() {
        // Arrange
        doctor.setDocName("Dr. First");

        // Act
        doctor.setDocName("Dr. Second");

        // Assert
        assertEquals("Dr. Second", doctor.getDocName());
    }

    @Test
    @DisplayName("Two Doctor instances are independent of each other")
    void twoInstances_areIndependent() {
        // Arrange
        Doctor d1 = new Doctor();
        Doctor d2 = new Doctor();

        // Act
        d1.setDocId(1);
        d2.setDocId(2);

        // Assert
        assertEquals(1, d1.getDocId());
        assertEquals(2, d2.getDocId());
        assertNotEquals(d1.getDocId(), d2.getDocId());
    }
}
