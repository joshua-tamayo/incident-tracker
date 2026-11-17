from datetime import datetime, timedelta, timezone

from stats import compute_stats

T0 = datetime(2026, 11, 17, 6, 0, 0, tzinfo=timezone.utc)


def row(severity, status, ack=None, res=None):
    return {
        "severity": severity,
        "status": status,
        "created_at": T0,
        "acknowledged_at": T0 + timedelta(seconds=ack) if ack is not None else None,
        "resolved_at": T0 + timedelta(seconds=res) if res is not None else None,
    }


def test_empty():
    stats = compute_stats([])
    assert stats["total"] == 0
    assert stats["mtta_seconds"] is None
    assert stats["mttr_seconds"] is None


def test_counts_and_averages():
    rows = [
        row("P1", "resolved", ack=60, res=600),
        row("P1", "resolved", ack=120, res=1200),
        row("P2", "acknowledged", ack=300),
        row("P3", "open"),
    ]
    stats = compute_stats(rows)
    assert stats["total"] == 4
    assert stats["by_status"] == {"open": 1, "acknowledged": 1, "resolved": 2}
    assert stats["by_severity"] == {"P1": 2, "P2": 1, "P3": 1}
    assert stats["mtta_seconds"] == 160.0
    assert stats["mttr_seconds"] == 900.0