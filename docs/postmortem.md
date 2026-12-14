# Blameless Postmortem — INC-001

## 1. Executive summary

On December 14, 2026, a controlled incident was introduced
into the Task API development environment to validate
observability and incident management capabilities.

The exercise introduced a configured 30% HTTP error rate
and 1200 ms of artificial response latency.

Prometheus detected both symptoms, Grafana displayed the
degradation, and centralized logs supported investigation.

The fault configuration was subsequently removed.

Recovery was confirmed through 22 successful validation
checks, inactive alert rules and an empty Alertmanager
alert list.

The incident was officially closed at 13:10:14 UTC.

## 2. Incident metadata

| Field | Value |
|---|---|
| Incident ID | INC-001 |
| Date | 2026-12-14 |
| Environment | Development |
| Service | Task API |
| Severity | Critical (simulated) |
| Status | Resolved |
| Production impact | None targeted |
| Total exercise duration | 58m 43s |

## 3. Impact

The controlled incident affected synthetic HTTP requests
sent to Task API in the development environment.

Observed dashboard values included:

- HTTP success rate: 70.50%.
- HTTP 5xx error rate: 29.50%.
- P95 response latency: 2.42 seconds.
- Available replicas: 2.

The service remained available at the infrastructure
level while its request-processing quality degraded.

No actual customer impact or production outage was
established during this exercise.

## 4. Root cause

The direct cause of the simulated incident was the
intentional activation of the application's fault
injection mechanism.

The following configuration was applied:

    FAULT_ERROR_RATE=0.30
    FAULT_LATENCY_MS=1200

These settings deliberately introduced request failures
and additional processing latency.

This was an authorized development exercise, not an
unintentional production configuration failure.

## 5. Detection

The incident was detected through two Prometheus alerts:

### TaskAPIHighErrorRate

- Threshold: HTTP 5xx error rate above 5%.
- Evaluation window: 2 minutes.
- Required duration: 1 minute.
- Severity: Critical.

### TaskAPIHighLatency

- Threshold: P95 response latency above 500 ms.
- Evaluation window: 2 minutes.
- Required duration: 1 minute.
- Severity: Warning.

The latency alert was first observed firing at 12:13:57 UTC.

Both alerts were observed firing at 12:14:12 UTC.

The replica availability alert remained inactive because
the observed degradation did not reduce the number of
available replicas below the configured threshold.

## 6. Diagnosis

The investigation used:

- Prometheus metrics.
- Grafana dashboards.
- Alertmanager alert information.
- Loki centralized logs.
- Kubernetes deployment inspection.

The correlation between HTTP errors, latency and healthy
replicas demonstrated that infrastructure availability
alone was insufficient to assess application health.

## 7. Mitigation and resolution

### Mitigation

At 12:49:17 UTC, the error-rate mitigation was initiated
by disabling the injected HTTP failures.

The artificial latency was retained temporarily to
demonstrate staged incident mitigation.

### Resolution

At 12:53:23 UTC, the recovery procedure was initiated.

The fault settings were restored to:

    FAULT_ERROR_RATE=0
    FAULT_LATENCY_MS=0

Both application replicas were subsequently verified to
have the normal configuration.

### Verification

At 13:06:12 UTC:

- 22 validation checks passed.
- 0 validation checks failed.
- All three alert rules were inactive and healthy.
- Alertmanager contained no Task API alerts.

The incident was officially closed at 13:10:14 UTC.

## 8. Five Whys analysis

### Analysis A — Simulated application degradation

**Why 1: Why did HTTP requests fail or become slow?**

Because the application deliberately generated errors
and introduced artificial latency.

**Why 2: Why did the application generate these symptoms?**

Because its fault injection mechanism was enabled.

**Why 3: Why was fault injection enabled?**

Because the deployment configuration was temporarily
modified during the controlled incident exercise.

**Why 4: Why was the deployment configuration modified?**

To reproduce measurable application-level degradation
without deliberately stopping the entire service.

**Why 5: Why was this degradation scenario selected?**

To validate symptom-based monitoring and demonstrate
the complete incident response lifecycle.

### Conclusion

The simulated incident originated from an intentional
test configuration.

No underlying application defect was established as
the cause of this controlled incident.

### Analysis B — Recovery verification difficulties

**Why 1: Why did an intermediate recovery validation fail?**

Because multiple checks depending on local service
connections failed.

**Why 2: Why were these connections unreliable?**

Local Kubernetes port-forward sessions were interrupted
or unavailable during verification.

**Why 3: Why was restarting the connections difficult?**

The port-forward helper encountered occupied local ports
and an empty-array handling error.

**Why 4: Why did the empty-array error occur?**

The script used strict unset-variable handling that was
incompatible with the observed empty-array behaviour
of the local Bash environment.

**Why 5: Why was this issue not identified earlier?**

The helper had not been sufficiently tested against
the macOS Bash environment and the scenario in which
all local ports were already occupied.

### Conclusion

Local tooling reliability and portability need additional
validation.

The successful subsequent validation supports the
diagnosis of a local verification issue rather than
a persistent application outage.

## 9. What went well

- Both symptom-based alerts detected the degradation.
- Grafana displayed the application-level impact.
- Kubernetes replica availability remained observable.
- Centralized logs supported incident investigation.
- Fault injection was restricted to the development context.
- Recovery restored the expected configuration.
- All 22 final validation checks passed.
- Incident timestamps and diagnostic evidence were retained.

## 10. What could be improved

- Reduce manual evidence collection time.
- Improve local port-forward reliability.
- Test monitoring scripts on macOS and Linux.
- Automatically capture alert transitions.
- Improve recovery configuration verification.
- Validate the replica availability alert independently.
- Improve reproducibility of the monitoring installation.

## 11. Corrective and preventive actions

The following actions are proposed for the project team.

| ID | Action | Priority | Proposed owner | Proposed deadline | Status |
|---|---|---|---|---|---|
| A01 | Improve port-forward script compatibility and lifecycle handling | High | Observability owner | 2026-12-16 | Implemented, further testing required |
| A02 | Add macOS and Linux script compatibility tests | Medium | Observability owner | 2026-12-18 | Open |
| A03 | Automate monitoring stack installation | High | Observability owner | 2026-12-18 | Open |
| A04 | Automate incident evidence collection | Medium | Incident management owner | 2026-12-21 | Open |
| A05 | Independently test the replica availability alert | Medium | Observability owner | 2026-12-18 | Open |
| A06 | Document SLO limitations and error budget interpretation | Medium | Observability owner | 2026-12-18 | Open |
| A07 | Add robust recovery configuration verification | Medium | Incident management owner | 2026-12-18 | Open |
| A08 | Review fault injection safeguards before production use | High | Application and infrastructure owners | 2026-12-21 | Open |

## 12. Lessons learned

A healthy Kubernetes deployment does not necessarily
mean that the application provides an acceptable
quality of service.

Monitoring should combine:

- Availability.
- Error rate.
- Response latency.
- Centralized logs.
- Service-level objectives.

Incident resolution should be based on measurable
recovery criteria rather than deployment status alone.

Local diagnostic tooling must also be reliable to avoid
delaying incident verification.

## 13. Evidence and references

- [Incident timeline](incident-timeline.md)
- [Incident response runbook](runbook.md)
- [Incident evidence](evidence/incident-001/)
- [Recovery validation](evidence/incident-001/recovery-validation.txt)
- [Alert transitions](evidence/incident-001/alert-transitions.log)
- [Recovery configuration](evidence/incident-001/recovery-config.txt)
- [All-clear timestamp](evidence/incident-001/all-clear-timestamp.txt)

## 14. Final conclusion

The controlled incident successfully demonstrated the
ability to detect, investigate, mitigate, resolve and
verify application degradation.

The exercise also identified improvements to local
observability tooling and incident response automation.

This postmortem is blameless and focuses on improving
system reliability, operational procedures and tooling.
