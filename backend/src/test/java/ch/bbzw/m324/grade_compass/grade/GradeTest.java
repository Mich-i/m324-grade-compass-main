package ch.bbzw.m324.grade_compass.grade;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;

class GradeTest {

    @Test
    void setValue_updatesGradeValue() {
        Grade grade = new Grade(1L, 4.0);

        grade.setValue(5.5);

        assertEquals(5.5, grade.getValue());
    }
}