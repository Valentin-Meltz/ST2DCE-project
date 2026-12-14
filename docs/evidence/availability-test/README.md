# Replica Availability Alert Validation

## Objective

Validate the TaskAPIReplicaUnavailable alert by temporarily
reducing the Task API deployment from two replicas to one.

## Environment

- Date: 2026-12-14
- Kubernetes context: kind-st2dce-dev
- Environment: Development
- Test type: Controlled loss of redundancy

## Timeline

All timestamps are UTC.

| Time | Event |
|---|---|
| 13:18:29 | Test initiated |
| 13:20:58 | Availability alert first observed firing |
| 13:23:31 | Restoration initiated |
| 13:26:42 | All 22 validation checks passed |
| 13:28:01 | All-clear |

## Results

- Availability alert successfully observed firing.
- Error-rate and latency alerts remained inactive
  during the recorded alert observations.
- Two replicas restored.
- All three alert rules inactive and healthy after recovery.
- Alertmanager returned no remaining Task API alerts.
- Final validation: 22 passed, 0 failed.

## Timing

- Observed detection delay: 2m 29s.
- Total exercise duration: 9m 32s.

## Known limitation

Local port-forward connections were interrupted during
the test and had to be restarted.

The exact alert firing time could not be observed because
of this interruption.

## Conclusion

The monitoring stack successfully detected a controlled
loss of redundancy and confirmed recovery after the
restoration of two replicas.

Status: PASSED.
