package lk.ousl.pulsehealth.patients;

import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;

import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

class PatientControllerTest {

    private SimpleMeterRegistry meters;
    private PatientController controller;

    @BeforeEach
    void setUp() {
        meters = new SimpleMeterRegistry();
        PatientRegistry registry = new PatientRegistry(meters, 50);
        controller = new PatientController(registry, "PulseHealth-Clinical", 103.81);
    }

    @Test
    void listsAllSeededMonitorsAcrossTwelveHospitals() {
        List<PatientAssignment> all = controller.list(null);
        assertEquals(50, all.size());

        List<PatientAssignment> hosp01 = controller.list("HOSP-01");
        assertTrue(hosp01.size() >= 4);
        assertTrue(hosp01.stream().allMatch(p -> "h01".equals(p.hospitalId())));
    }

    @Test
    void resolvesMonitorDeviceIdToPatientAndIncrementsMetric() {
        ResponseEntity<PatientAssignment> found = controller.byDeviceId("bm-01-000");
        assertEquals(HttpStatus.OK, found.getStatusCode());
        assertNotNull(found.getBody());
        assertEquals("HOSP-01", found.getBody().hospitalBranch());

        ResponseEntity<PatientAssignment> byRef = controller.byPatientRef(found.getBody().patientRef());
        assertEquals(HttpStatus.OK, byRef.getStatusCode());
        assertEquals("bm-01-000", byRef.getBody().deviceId());

        assertEquals(2.0, meters.counter("patient.lookup.requests").count());
    }

    @Test
    void returnsNotFoundForUnknownPatientOrDevice() {
        assertEquals(HttpStatus.NOT_FOUND, controller.byPatientRef("p-does-not-exist").getStatusCode());
        assertEquals(HttpStatus.NOT_FOUND, controller.byDeviceId("bm-99-999").getStatusCode());
    }

    @Test
    void upsertsAssignmentAndRejectsInvalidInput() {
        ResponseEntity<PatientAssignment> bad = controller.assign("p-new",
                new PatientController.AssignRequest("", "h02", "ICU", "B-09"));
        assertEquals(HttpStatus.BAD_REQUEST, bad.getStatusCode());

        ResponseEntity<PatientAssignment> ok = controller.assign("p-new",
                new PatientController.AssignRequest("bm-02-999", "HOSP-02", "ICU", "B-09"));
        assertEquals(HttpStatus.OK, ok.getStatusCode());
        assertEquals("h02", ok.getBody().hospitalId());
        assertEquals("HOSP-02", ok.getBody().hospitalBranch());
        assertEquals("bm-02-999", controller.byDeviceId("bm-02-999").getBody().deviceId());
    }

    @Test
    void finopsSummaryReportsBudgetAndHospitalCoverage() {
        Map<String, Object> summary = controller.finopsSummary();
        assertEquals("patient-service", summary.get("service"));
        assertEquals("PulseHealth-Clinical", summary.get("costCenter"));
        assertEquals(103.81, summary.get("monthlyBudgetUsd"));
        assertEquals(50, summary.get("activeMonitors"));
        assertEquals(12, summary.get("hospitalsCovered"));
    }
}
