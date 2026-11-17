CREATE TABLE IF NOT EXISTS incidents (
    id              SERIAL PRIMARY KEY,
    title           TEXT        NOT NULL,
    severity        TEXT        NOT NULL CHECK (severity IN ('P1', 'P2', 'P3')),
    status          TEXT        NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'acknowledged', 'resolved')),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    acknowledged_at TIMESTAMPTZ,
    resolved_at     TIMESTAMPTZ
);