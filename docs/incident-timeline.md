# Incident Timeline — INC-001

## 1. Incident overview

| Field | Value |
|---|---|
| Incident ID | INC-001 |
| Date | 2026-12-14 |
| Service | Task API |
| Environment | kind-st2dce-dev |
| Incident type | Controlled fault injection |
| Severity | Critical (simulated) |
| Status | Resolved |
| Timezone | UTC |

## 2. Incident objective

This controlled exercise validates the observability and
incident management capabilities of Task API.

The exercise covers the following lifecycle:

1. Detect
2. Diagnose
3. Mitigate
4. Fix
5. Verify
6. All-clear

No production environment was targeted.

## 3. Timeline

All timestamps are expressed in UTC.

| Time | Phase | Event |
|---|---|---|
| 12:08:53 | Baseline | Initial baseline timestamp recorded |
| 12:11:31 | Injection | Fault injection initiated with a 30% error rate and 1200 ms artificial latency |
| 12:13:57 | Detect | TaskAPIHighLatency observed firing; TaskAPIHighErrorRate pending |
| 12:14:12 | Detect | Both error-rate and latency alerts observed firing |
| 12:14:27 | Detect | Both alerts remain firing |
| 12:14:42 | Detect | Both alerts remain firing |
| 12:14:57 | Detect | Both alerts remain firing |
| 12:49:17 | Mitigate | Error-rate mitigation initiated |
| 12:53:23 | Fix | Full recovery procedure initiated |
| 12:57:44 | Verify | Validation attempt failed: 3 passed, 19 failed |
| 13:06:12 | Verify | Full validation succeeded: 22 passed, 0 failed |
| 13:10:14 | All-clear | Incident officially closed |

## 4. Observed symptoms

During the incident, the Grafana dashboard displayed:

- HTTP success rate: 70.50%
- HTTP 5xx error rate: 29.50%
- P95 response latency: 2.42 seconds
- Available replicas: 2

The application remained deployed and reachable, but its
request-processing performance was degraded.

Kubernetes replica availability alone was therefore
insufficient to detect this incident.

## 5. Alert behaviour

| Alert | During incident | After recovery |
|---|---|---|
| TaskAPIHighErrorRate | Firing | Inactive |
| TaskAPIHighLatency | Firing | Inactive |
| TaskAPIReplicaUnavailable | Inactive | Inactive |

Both symptom-based alerts successfully detected the
controlled degradation.

The replica availability alert correctly remained inactive
during the observed alert transitions.

## 6. Recovery verification

The following recovery conditions were confirmed:

- Two available application replicas.
- FAULT_ERROR_RATE restored to 0 on both replicas.
- FAULT_LATENCY_MS restored to 0 on both replicas.
- All 22 observability validation checks passed.
- All three Prometheus alert rules were inactive and healthy.
- Alertmanager returned an empty Task API alert list.
- Centralized structured logs remained available.

## 7. Incident duration

| Indicator | Duration |
|---|---|
| Observed time to detection | 2m 26s |
| Observed time until both alerts were firing | 2m 41s |
| Time to mitigation initiation | 37m 46s |
| Time to recovery initiation | 41m 52s |
| Time to successful validation | 54m 41s |
| Total exercise duration until all-clear | 58m 43s |

These durations include manual investigation, evidence
collection and local troubleshooting.

They must not be interpreted as production recovery
performance measurements.

## 8. Evidence

Evidence is stored in:

    docs/evidence/incident-001/

Primary evidence files:

- baseline-timestamp.txt
- injection.txt
- fault-config.json
- alert-transitions.log
- mitigation-timestamp.txt
- recovery.txt
- recovery-config.txt
- recovery-validation.txt
- recovery-alerts.txt
- alertmanager-recovered.json
- all-clear-timestamp.txt

Additional screenshots and diagnostic exports are stored
in the same directory when available.

## 9. Conclusion

The exercise demonstrated that symptom-based monitoring
can detect application degradation even when Kubernetes
replicas remain available.

The controlled incident was resolved and the observability
stack successfully validated after recovery.
