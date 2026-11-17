STATUSES = ("open", "acknowledged", "resolved")
SEVERITIES = ("P1", "P2", "P3")


def _average_seconds(values):
    if not values:
        return None
    return round(sum(values) / len(values), 1)


def compute_stats(rows):
    by_status = {s: 0 for s in STATUSES}
    by_severity = {s: 0 for s in SEVERITIES}
    ack_times = []
    resolve_times = []
    for r in rows:
        by_status[r["status"]] += 1
        by_severity[r["severity"]] += 1
        if r["acknowledged_at"] is not None:
            ack_times.append((r["acknowledged_at"] - r["created_at"]).total_seconds())
        if r["resolved_at"] is not None:
            resolve_times.append((r["resolved_at"] - r["created_at"]).total_seconds())
    return {
        "total": len(rows),
        "by_status": by_status,
        "by_severity": by_severity,
        "mtta_seconds": _average_seconds(ack_times),
        "mttr_seconds": _average_seconds(resolve_times),
    }