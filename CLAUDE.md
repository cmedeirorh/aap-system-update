# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Common Commands

```bash
# Install all required Ansible collections (includes ansible.platform, ansible.controller, infra.aap_configuration, containers.podman, and patching collections)
ansible-galaxy collection install -r collections/requirements.yml

# Run a playbook (inventory defaults to inventories/hosts.yml via ansible.cfg)
ansible-playbook playbooks/patch_all_security.yml
ansible-playbook playbooks/patch_all_security.yml -l rhel_servers

# Run with extra vars
ansible-playbook playbooks/patch_cve.yml \
  -e "patch_cve_ids=['CVE-2024-1234','CVE-2024-5678']"

# Apply AAP Configuration as Code
ansible-playbook config_as_code/playbook_dispatch.yml \
  -e controller_hostname=https://aap.example.com \
  -e controller_username=admin \
  -e controller_password=secret

# Run with Ansible Vault
ansible-playbook playbooks/patch_with_servicenow.yml \
  -e @servicenow_creds.yml --ask-vault-pass

# Test with selective tags (no changes applied)
ansible-playbook playbooks/patch_all_security.yml --tags report
ansible-playbook playbooks/patch_cve.yml --tags cve

# Test WinRM connectivity
ansible windows_host -m ansible.windows.win_ping

# Check OS family of a host
ansible myhost -m setup -a "filter=ansible_os_family"

# Post-maintenance health checks
ansible-playbook playbooks/maintenance_validation.yml -l rhel_servers
ansible-playbook playbooks/maintenance_validation_simple.yml   # role defaults only
ansible-playbook tests/test_maintenance_validation.yml -c local -i localhost,

# Spin up test environment for maintenance_validation (nginx, gunicorn, Redis, PostgreSQL, podman)
ansible-playbook setup/setup_test_env.yml -i localhost, -c local

# Molecule testing (requires Molecule and Docker)
molecule test
```

## Architecture

### Role: `system_patching`

The core role. `tasks/main.yml` is the orchestrator — it calls sub-task files in this sequence:

1. **assert.yml** — pre-flight validation of variable combinations
2. **maintenance_window.yml** — fails if current time is outside the allowed window (host local time)
3. **servicenow.yml** — creates or validates a Change Request
4. **snapshot.yml** — takes a pre-patch snapshot (VMware / AWS / Azure / GCP / oVirt)
5. **report_pre.yml** — collects pre-patch system state
6. **cve_scan.yml** (phase=pre) — OS-native CVE enumeration
7. **cve_lookup.yml** — resolves CVE IDs → package names via vendor APIs (only when `patch_mode: cve`)
8. Pre-patch hooks and service stops
9. **servicenow_implement.yml** — advances CR to implement state
10. OS-specific patch tasks (`patch_rhel.yml`, `patch_debian.yml`, `patch_suse.yml`, `patch_amazon.yml`, `patch_windows.yml`) inside a `block`/`rescue` — the rescue calls `servicenow_fail.yml` and `rollback.yml` on failure
11. Post-patch hooks and service restarts
12. **report_post.yml** — generates HTML/TXT/JSON reports
13. **cve_scan.yml** (phase=post) — post-patch CVE scan; computes `fixed_in_run` diff
14. **report_db_push.yml** — SSHes to the report server and runs SQL via `podman exec psql`
15. **servicenow_close.yml** — closes the CR
16. **snapshot_cleanup.yml** — deletes snapshot if `patch_snapshot_cleanup_on_success: true`
17. **notify.yml** — Slack / email / webhook

**OS detection**: `ansible_os_family` drives which patch task runs. Amazon Linux is a special case — it matches `RedHat` for `os_family` but is detected by `ansible_distribution == "Amazon"` and routed to `patch_amazon.yml` instead.

**`patch_run_uuid`**: Generated from `awx_job_id` (when running in AAP) or `ansible_date_time.iso8601_micro` via `to_uuid`. Used as the foreign key across all five report database tables (`patch_runs`, `patch_packages`, `cve_findings`, `system_facts`, `available_updates`).

### Role: `maintenance_validation`

Runs after a patching window, reboot, or OS update to verify the system came back healthy. All categories are disabled by default; `tasks/main.yml` conditionally includes each sub-task file based on its `_enabled` flag.

Seven sub-task files map to seven check categories:

| File | Checks |
|---|---|
| `system_checks.yml` | Uptime (proves reboot), kernel version, disk free %, pending reboot flag |
| `service_checks.yml` | systemd `active` + `enabled` per listed service, with retry |
| `application_checks.yml` | `pgrep`, PID file, `wait_for port`, HTTP URI + status code |
| `container_checks.yml` | `podman`/`docker inspect` → `running`; `podman pod inspect` for pods; runtime auto-detected |
| `postgresql_checks.yml` | `pg_isready`, version, DB existence via `pg_database`, R/W temp-table test, replication lag |
| `filesystem_checks.yml` | Mount point presence (`ansible_mounts`), LVM (`vgs`), mdadm RAID (`/proc/mdstat`) |
| `log_checks.yml` | `journalctl -p 3 -b 0` error scan (warn or fail), `journalctl --grep` per custom pattern |

**Survey wrapper**: `playbooks/maintenance_validation_survey.yml` converts comma-separated strings from AAP survey answers into the YAML lists the role expects (e.g., `health_check_services_csv` → `health_check_services`).

**Test environment**: `setup/` contains playbooks that build nginx, gunicorn, Celery, Redis, PostgreSQL, and podman resources on a local host so all check categories can be exercised. Run `setup/setup_test_env.yml` to provision everything at once.

### Role: `report_server`

Deploys a centralised reporting stack on a RHEL 9+ host using rootless podman containers managed by systemd Quadlet units:

- **PostgreSQL 16** — stores all patch history (bound to `127.0.0.1:5432`, not exposed externally)
- **Grafana 11** — pre-built dashboards (bound to `127.0.0.1:3000`, not exposed externally)
- **nginx** — TLS termination on 443, proxies to Grafana; redirects HTTP 80 → HTTPS

**Critical**: Database access from managed nodes and the controller works by SSHing to the report node and running SQL inside the PostgreSQL container via `podman exec psql`. No TCP connections are opened from outside to port 5432. This means `community.postgresql` and `psycopg2` are **not** required in the EE.

### Configuration as Code (`config_as_code/`)

`playbook_dispatch.yml` is the entry point. It runs on `localhost`, loads every `.yml` file in the `config_as_code/` directory via `include_vars`, then calls `infra.aap_configuration.dispatch` to create/update all AAP objects idempotently.

Key vars in the dispatch playbook: `aap_organization` (default `"Ansible Product Demos (APD)"`), `machine_credential`, `default_inventory`, `cac_inventory` (default `"Maintenance Validation"` — inventory used by PMC job templates).

**System Update resources** (under `{{ aap_organization }}`): 4 custom credential types, 1 project, 1 inventory with SCM source, 7 job templates, 3 workflow job templates.

**Maintenance Validation resources** (under `Default` org): 1 project (this repo), 1 placeholder inventory, 8 survey-driven job templates (one per check category plus a full-check template), 1 workflow that runs all 7 category templates in parallel.

## Key Design Decisions

- **No `community.postgresql`**: Database writes use `ansible.builtin.shell` with `podman exec` on the report server over SSH. This avoids installing psycopg2 in the EE.
- **CVE IDs can be a string or list**: `_patch_cve_ids_list` normalizes `patch_cve_ids` to a list at the start of `main.yml` to handle both extra-var formats.
- **Reporting never aborts patching**: All `report_db_push.yml` and notification tasks use `ignore_errors: true` or similar — a database or notification failure does not fail the patch run.
- **`patch_snapshot_provider: aap`**: Special provider that uses AAP's snapshot capability; requires a `System Update | AAP Token` credential.
