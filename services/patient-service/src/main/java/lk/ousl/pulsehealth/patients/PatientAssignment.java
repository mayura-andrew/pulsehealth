package lk.ousl.pulsehealth.patients;

import java.time.Instant;

/**
 * Maps a pseudonymous patientRef to a bedside monitor deviceId, hospital branch,
 * and ward/bed location. Keeps PHI out of Event Hubs telemetry streams.
 */
public record PatientAssignment(
        String patientRef,
        String deviceId,
        String hospitalId,
        String hospitalBranch,
        String ward,
        String bed,
        Instant assignedAt
) {
}
