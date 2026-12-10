#!/usr/bin/env python3
"""
Patch reporting DB push script.
Reads /tmp/patch_run_data.json and inserts it into the patch reporting database.
Called by report_db_push.yml via delegate_to on the report server.
Requires python3-psycopg2.
"""
import json
import sys
import psycopg2

data_file = "/tmp/patch_run_data.json"

try:
    with open(data_file) as f:
        d = json.load(f)
except Exception as e:
    print(f"ERROR reading {data_file}: {e}", file=sys.stderr)
    sys.exit(1)

conn_args = {
    "host":     d["db_host"],
    "port":     int(d["db_port"]),
    "dbname":   d["db_name"],
    "user":     d["db_user"],
    "password": d["db_password"],
}

try:
    conn = psycopg2.connect(**conn_args)
    conn.autocommit = False
    cur = conn.cursor()

    # 1. Upsert host
    cur.execute("""
        INSERT INTO patch_hosts
            (hostname, os_family, distribution, distribution_version,
             architecture, ip_address, last_seen)
        VALUES (%s, %s, %s, %s, %s, %s, NOW())
        ON CONFLICT (hostname) DO UPDATE SET
            os_family            = EXCLUDED.os_family,
            distribution         = EXCLUDED.distribution,
            distribution_version = EXCLUDED.distribution_version,
            architecture         = EXCLUDED.architecture,
            ip_address           = EXCLUDED.ip_address,
            last_seen            = NOW()
        RETURNING id
    """, (
        d["hostname"], d["os_family"], d["distribution"],
        d["distribution_version"], d["architecture"], d["ip_address"],
    ))
    host_id = cur.fetchone()[0]

    # 2. Insert patch run
    cur.execute("""
        INSERT INTO patch_runs
            (run_uuid, host_id, started_at, completed_at, patch_mode, status,
             rebooted, packages_updated_count, kernel_before, kernel_after,
             servicenow_cr, initiated_by, eda_triggered, snapshot_provider)
        VALUES (%s, %s, %s, NOW(), %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        RETURNING id
    """, (
        d["run_uuid"], host_id, d["started_at"], d["patch_mode"], d["status"],
        d["rebooted"], d["packages_updated_count"],
        d["kernel_before"], d["kernel_after"],
        d["servicenow_cr"], d["initiated_by"],
        d["eda_triggered"], d["snapshot_provider"],
    ))
    run_id = cur.fetchone()[0]

    # 3. Packages
    for pkg in d.get("packages", []):
        cur.execute(
            "INSERT INTO patch_packages (run_id, package_name) VALUES (%s, %s)",
            (run_id, pkg),
        )

    # 4. Pre-patch CVEs
    post_cve_ids = {c["cve_id"] for c in d.get("cve_post", [])}
    for cve in d.get("cve_pre", []):
        cur.execute("""
            INSERT INTO cve_findings
                (host_id, run_id, scan_phase, cve_id, severity,
                 affected_package, description, fixed_in_run)
            VALUES (%s, %s, 'pre', %s, %s, %s, %s, %s)
        """, (
            host_id, run_id, cve["cve_id"],
            cve.get("severity", "unknown"),
            cve.get("affected_package", ""),
            cve.get("description", ""),
            cve["cve_id"] not in post_cve_ids,
        ))

    # 5. Post-patch CVEs
    for cve in d.get("cve_post", []):
        cur.execute("""
            INSERT INTO cve_findings
                (host_id, run_id, scan_phase, cve_id, severity,
                 affected_package, description, fixed_in_run)
            VALUES (%s, %s, 'post', %s, %s, %s, %s, false)
        """, (
            host_id, run_id, cve["cve_id"],
            cve.get("severity", "unknown"),
            cve.get("affected_package", ""),
            cve.get("description", ""),
        ))

    # 6. System facts
    cur.execute(
        "INSERT INTO system_facts (host_id, run_id, facts) VALUES (%s, %s, %s::jsonb)",
        (host_id, run_id, json.dumps(d.get("system_facts", {}))),
    )

    conn.commit()
    print(f"OK host_id={host_id} run_id={run_id}")

except Exception as e:
    if conn:
        conn.rollback()
    print(f"ERROR: {e}", file=sys.stderr)
    sys.exit(1)
finally:
    try:
        cur.close()
        conn.close()
    except Exception:
        pass
