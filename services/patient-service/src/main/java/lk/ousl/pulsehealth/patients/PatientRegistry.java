package lk.ousl.pulsehealth.patients;

import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.time.Instant;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Collectors;

/**
 * In-memory registry of bedside monitor -> patient assignments across the 12 regional hospitals.
 * Seeds deterministic mappings that match DeviceSimulatorApplication's device fleet.
 */
@Service
public class PatientRegistry {

    private static final String[] WARDS = {"ICU", "CCU", "Ward-A", "Ward-B"};

    private final ConcurrentHashMap<String, PatientAssignment> byPatient = new ConcurrentHashMap<>();
    private final ConcurrentHashMap<String, String> patientByDevice = new ConcurrentHashMap<>();
    private final Counter lookupCounter;

    public PatientRegistry(MeterRegistry meters,
                           @Value("${pulse.sim-devices:50}") int simDevices) {
        this.lookupCounter = meters.counter("patient.lookup.requests");
        Gauge.builder("patient.registry.size", byPatient, Map::size)
                .description("Number of active patient-to-bedside-monitor mappings")
                .register(meters);

        seedFleet(simDevices);
    }

    private void seedFleet(int count) {
        Instant seededAt = Instant.now();
        for (int i = 0; i < count; i++) {
            int hospital = (i % 12) + 1;
            String hospitalId = String.format("h%02d", hospital);
            String hospitalBranch = String.format("HOSP-%02d", hospital);
            String deviceId = String.format("bm-%02d-%03d", hospital, i);
            String patientRef = "p-" + Integer.toHexString(("patient-" + i).hashCode() & 0xffffff);
            String ward = WARDS[i % WARDS.length];
            String bed = String.format("B-%02d", (i / 12) + 1);
            upsert(new PatientAssignment(patientRef, deviceId, hospitalId, hospitalBranch, ward, bed, seededAt));
        }
    }

    public List<PatientAssignment> list(String hospitalFilter) {
        lookupCounter.increment();
        String normalized = normalizeHospital(hospitalFilter);
        return byPatient.values().stream()
                .filter(p -> normalized == null
                        || p.hospitalId().equalsIgnoreCase(normalized)
                        || p.hospitalBranch().equalsIgnoreCase(hospitalFilter.trim()))
                .sorted(Comparator.comparing(PatientAssignment::hospitalId)
                        .thenComparing(PatientAssignment::deviceId))
                .toList();
    }

    public Optional<PatientAssignment> findByPatientRef(String patientRef) {
        lookupCounter.increment();
        return Optional.ofNullable(byPatient.get(patientRef));
    }

    public Optional<PatientAssignment> findByDeviceId(String deviceId) {
        lookupCounter.increment();
        String patientRef = patientByDevice.get(deviceId);
        return patientRef == null ? Optional.empty() : Optional.ofNullable(byPatient.get(patientRef));
    }

    public PatientAssignment upsert(PatientAssignment assignment) {
        PatientAssignment previous = byPatient.put(assignment.patientRef(), assignment);
        if (previous != null && !previous.deviceId().equals(assignment.deviceId())) {
            patientByDevice.remove(previous.deviceId(), assignment.patientRef());
        }
        patientByDevice.put(assignment.deviceId(), assignment.patientRef());
        return assignment;
    }

    public Map<String, Long> countByHospital() {
        return byPatient.values().stream()
                .collect(Collectors.groupingBy(PatientAssignment::hospitalBranch, Collectors.counting()));
    }

    public int totalMappings() {
        return byPatient.size();
    }

    /** Accepts both "h01" and "HOSP-01" formats. */
    static String normalizeHospital(String raw) {
        if (raw == null || raw.isBlank()) {
            return null;
        }
        String trimmed = raw.trim().toUpperCase(Locale.ROOT);
        if (trimmed.startsWith("HOSP-")) {
            return "h" + trimmed.substring(5);
        }
        return raw.trim().toLowerCase(Locale.ROOT);
    }
}
