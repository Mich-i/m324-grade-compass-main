
package ch.bbzw.m324.grade_compass.grade;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
class GradeIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private GradeRepository repository;

    @BeforeEach
    void cleanDatabase() {
        repository.deleteAll();
    }

    private void createGrade(Long subjectId, double value) throws Exception {
        mockMvc.perform(post("/api/grades")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"subjectId\":" + subjectId
                        + ",\"value\":" + value + "}"))
                .andExpect(status().isCreated());
    }

    @Test
    void createThenList_showsCreatedGrade() throws Exception {
        createGrade(1L, 5.5);

        mockMvc.perform(get("/api/grades"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].subjectId").value(1))
                .andExpect(jsonPath("$[0].value").value(5.5));
    }

    @Test
    void create_invalidGradeValue_returns400AndStoresNothing() throws Exception {
        mockMvc.perform(post("/api/grades")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"subjectId\":1,\"value\":7.0}"))
                .andExpect(status().isBadRequest());

        assertThat(repository.count()).isZero();
    }

    @Test
    void create_gradeWithMoreThanTwoDecimals_isRounded() throws Exception {
        createGrade(1L, 4.567);

        assertThat(repository.count()).isEqualTo(1);
        assertThat(repository.findAll().get(0).getValue()).isEqualTo(4.57);
    }

    @Test
    void create_gradeWithNonExistingSubjectId_currentlyAcceptsGrade() throws Exception {
        createGrade(999L, 5.0);

        assertThat(repository.count()).isEqualTo(1);
        assertThat(repository.findAll().get(0).getSubjectId()).isEqualTo(999L);
    }
}
