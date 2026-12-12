package lk.ousl.pulsehealth.patients;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;
import java.util.List;
import java.util.Map;

/**
 * REST API for patient-to-bedside-monitor mapping across 12 regional hospitals,
 * plus FinOps governance metadata for Member 5 observability.
 */
@RestController
@RequestMapping("/api/v1/patients")
public class PatientController {

    private final PatientRegistry registry;
    private final String costCenter;
    private final double monthlyBudgetUsd;

    public PatientController(PatientRegistry registry,
                             @Value("${pulse.finops.cost-center:PulseHealth-Clinical}") String costCenter,
                             @Value("${pulse.finops.monthly-budget-usd:103.81}") double monthlyBudgetUsd) {
        this.registry = registry;
        this.costCenter = costCenter;
        this.monthlyBudgetUsd = monthlyBudgetUsd;
    }

    @GetMapping
    public List<PatientAssignment> list(@RequestParam(required = false) String hospitalId) {
        return registry.list(hospitalId);
    }

    @GetMapping("/{patientRef}")
    public ResponseEntity<PatientAssignment> byPatientRef(@PathVariable String patientRef) {
        return registry.findByPatientRef(patientRef)
                .map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    @GetMapping("/by-device/{deviceId}")
    public ResponseEntity<PatientAssignment> byDeviceId(@PathVariable String deviceId) {
        return registry.findByDeviceId(deviceId)
                .map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    @PutMapping("/{patientRef}")
    public ResponseEntity<PatientAssignment> assign(@PathVariable String patientRef,
                                                    @RequestBody AssignRequest request) {
        if (request == null || request.deviceId() == null || request.deviceId().isBlank()
                || request.hospitalId() == null || request.hospitalId().isBlank()) {
            return ResponseEntity.badRequest().build();
        }
        String normalizedHospital = PatientRegistry.normalizeHospital(request.hospitalId());
        String branch = normalizedHospital.startsWith("h") && normalizedHospital.length() == 3
                ? "HOSP-" + normalizedHospital.substring(1)
                : request.hospitalId().trim();
        PatientAssignment saved = registry.upsert(new PatientAssignment(
                patientRef,
                request.deviceId().trim(),
                normalizedHospital,
                branch,
                request.ward() == null || request.ward().isBlank() ? "Ward-A" : request.ward().trim(),
                request.bed() == null || request.bed().isBlank() ? "B-01" : request.bed().trim(),
                Instant.now()));
        return ResponseEntity.ok(saved);
    }

    @GetMapping("/finops/summary")
    public Map<String, Object> finopsSummary() {
        return Map.of(
                "service", "patient-service",
                "costCenter", costCenter,
                "monthlyBudgetUsd", monthlyBudgetUsd,
                "activeMonitors", registry.totalMappings(),
                "hospitalsCovered", registry.countByHospital().size(),
                "monitorsByHospital", registry.countByHospital()
        );
    }

    public record AssignRequest(String deviceId, String hospitalId, String ward, String bed) {
    }
}
