-- Patch Reporting Database Schema
-- All CREATE statements use IF NOT EXISTS for idempotency

CREATE TABLE IF NOT EXISTS patch_hosts (
    id          SERIAL PRIMARY KEY,
    hostname    TEXT UNIQUE NOT NULL,
    os_family   TEXT,
    distribution TEXT,
    distribution_version TEXT,
    architecture TEXT,
    ip_address  TEXT,
    first_seen  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS patch_runs (
    id                      SERIAL PRIMARY KEY,
    run_uuid                TEXT NOT NULL,
    host_id                 INTEGER NOT NULL REFERENCES patch_hosts(id) ON DELETE CASCADE,
    started_at              TIMESTAMPTZ NOT NULL,
    completed_at            TIMESTAMPTZ,
    patch_mode              TEXT,
    status                  TEXT,
    rebooted                BOOLEAN DEFAULT FALSE,
    packages_updated_count  INTEGER DEFAULT 0,
    kernel_before           TEXT,
    kernel_after            TEXT,
    servicenow_cr           TEXT,
    initiated_by            TEXT,
    eda_triggered           BOOLEAN DEFAULT FALSE,
    snapshot_provider       TEXT
);

CREATE TABLE IF NOT EXISTS patch_packages (
    id              SERIAL PRIMARY KEY,
    run_id          INTEGER NOT NULL REFERENCES patch_runs(id) ON DELETE CASCADE,
    package_name    TEXT NOT NULL,
    version_before  TEXT,
    version_after   TEXT
);

CREATE TABLE IF NOT EXISTS cve_findings (
    id               SERIAL PRIMARY KEY,
    host_id          INTEGER NOT NULL REFERENCES patch_hosts(id) ON DELETE CASCADE,
    run_id           INTEGER NOT NULL REFERENCES patch_runs(id) ON DELETE CASCADE,
    scan_phase       TEXT NOT NULL,
    cve_id           TEXT NOT NULL,
    severity         TEXT,
    description      TEXT,
    affected_package TEXT,
    fixed_in_run     BOOLEAN DEFAULT FALSE,
    scanned_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS system_facts (
    id           SERIAL PRIMARY KEY,
    host_id      INTEGER NOT NULL REFERENCES patch_hosts(id) ON DELETE CASCADE,
    run_id       INTEGER NOT NULL REFERENCES patch_runs(id) ON DELETE CASCADE,
    facts        JSONB NOT NULL,
    captured_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS available_updates (
    id                SERIAL PRIMARY KEY,
    host_id           INTEGER NOT NULL REFERENCES patch_hosts(id) ON DELETE CASCADE,
    scanned_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    package_name      TEXT NOT NULL,
    available_version TEXT
);

CREATE TABLE IF NOT EXISTS available_update_cves (
    id           SERIAL PRIMARY KEY,
    host_id      INTEGER NOT NULL REFERENCES patch_hosts(id) ON DELETE CASCADE,
    scanned_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    cve_id       TEXT NOT NULL,
    severity     TEXT,
    package_name TEXT NOT NULL
);

-- Errata column (added after initial schema; idempotent)
ALTER TABLE available_update_cves ADD COLUMN IF NOT EXISTS errata_id TEXT;

-- Extended host facts (added after initial schema; idempotent)
ALTER TABLE patch_hosts ADD COLUMN IF NOT EXISTS fqdn TEXT;
ALTER TABLE patch_hosts ADD COLUMN IF NOT EXISTS cpu_count INTEGER;
ALTER TABLE patch_hosts ADD COLUMN IF NOT EXISTS mem_total_mb INTEGER;
ALTER TABLE patch_hosts ADD COLUMN IF NOT EXISTS kernel TEXT;
ALTER TABLE patch_hosts ADD COLUMN IF NOT EXISTS virtualization_type TEXT;
ALTER TABLE patch_hosts ADD COLUMN IF NOT EXISTS product_name TEXT;
ALTER TABLE patch_hosts ADD COLUMN IF NOT EXISTS system_vendor TEXT;
ALTER TABLE patch_hosts ADD COLUMN IF NOT EXISTS selinux_mode TEXT;

-- Indexes
CREATE INDEX IF NOT EXISTS idx_patch_runs_host        ON patch_runs(host_id);
CREATE INDEX IF NOT EXISTS idx_patch_runs_started     ON patch_runs(started_at DESC);
CREATE INDEX IF NOT EXISTS idx_cve_findings_host      ON cve_findings(host_id);
CREATE INDEX IF NOT EXISTS idx_cve_findings_cve_id    ON cve_findings(cve_id);
CREATE INDEX IF NOT EXISTS idx_cve_findings_phase     ON cve_findings(scan_phase);
CREATE INDEX IF NOT EXISTS idx_system_facts_host      ON system_facts(host_id);
CREATE INDEX IF NOT EXISTS idx_system_facts_captured  ON system_facts(captured_at DESC);
CREATE INDEX IF NOT EXISTS idx_available_updates_host    ON available_updates(host_id);
CREATE INDEX IF NOT EXISTS idx_available_updates_scanned ON available_updates(scanned_at DESC);
CREATE INDEX IF NOT EXISTS idx_available_update_cves_host ON available_update_cves(host_id);
CREATE INDEX IF NOT EXISTS idx_available_update_cves_cve  ON available_update_cves(cve_id);
