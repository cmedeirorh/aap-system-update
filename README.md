# System Updates Automation with Ansible

An Ansible role for automated, cross-platform system patching. Supports every major Linux distribution and Windows, with optional CVE-based patching, before/after HTML/JSON reports, ServiceNow Change Request lifecycle management, and automatic rollback using VM snapshots.

---

## Supported Platforms

| OS Family | Distributions | Package Manager |
|-----------|--------------|-----------------|
| Red Hat   | RHEL 8/9/10, CentOS, Rocky Linux, AlmaLinux, Oracle Linux, Fedora | `dnf` |
| Debian    | Ubuntu 20.04/22.04/24.04, Debian 11/12 | `apt` |
| Raspberry Pi | Raspberry Pi OS (Bullseye / Bookworm) | `apt` |
| SUSE      | SLES 15.x, openSUSE Leap 15.x, openSUSE Tumbleweed | `zypper` |
| Amazon    | Amazon Linux 2 (`yum`), Amazon Linux 2023 (`dnf`) | `yum` / `dnf` |
| Windows   | Windows Server 2016 / 2019 / 2022 / 2025 | `win_updates` |

---

## Features

- **Universal OS detection** — the role auto-detects the OS family and delegates to the correct patching tasks; no per-host configuration needed.
- **Patch modes**: `all`, `security`, `cve`, `custom` — apply everything, security-only, specific CVEs, or a hand-picked package list.
- **CVE-based patching** — provide one or more CVE IDs; the role queries vendor APIs (Red Hat Security Data API, Ubuntu CVE Tracker, SUSE zypper, MSRC for Windows) to resolve the required packages and applies them.
- **Before/after reports** — generates HTML, plain text, and JSON reports capturing the system state before and after patching, including kernel version, packages changed, and reboot status.
- **ServiceNow Change Request integration** — creates, advances through states, and closes a Change Request automatically using the `servicenow.itsm` collection. Optionally enforces that a CR must be in an approved state before patching begins.
- **Snapshot + rollback** — takes a pre-patch snapshot (VMware, AWS AMI, Azure disk) and optionally rolls back automatically if patching fails.
- **Maintenance window enforcement** — fails the play if the current time is outside your defined window.
- **Notifications** — Slack, email, or generic webhook on completion.
- **Pre/post hooks** — include your own task files before or after patching.
- **Service management** — stop services before patching, restart them after.

---

## Requirements

### Ansible controller

- Ansible >= 2.15
- Python >= 3.9

### Managed nodes

| Platform | Requirements |
|----------|-------------|
| Linux    | SSH access, `sudo`/`become`, Python 3 |
| Windows  | WinRM configured (HTTP port 5985 or HTTPS 5986), PowerShell 5.1+ |
| Raspberry Pi | Same as Linux — SSH + Python 3 |

### Collections

Install all required collections:

```bash
ansible-galaxy collection install -r collections/requirements.yml
```

The `collections/requirements.yml` in this repository installs:

| Collection | Purpose |
|------------|---------|
| `ansible.posix` | POSIX utilities (`seboolean`, `firewalld`) |
| `ansible.windows` | Windows modules (`win_updates`, `win_reboot`, etc.) |
| `community.general` | `zypper`, `slack`, `mail`, and others |
| `community.windows` | Additional Windows modules |
| `servicenow.itsm` | ServiceNow ITSM Change Request management |
| `containers.podman` | Rootless podman containers (report server) |
| `infra.aap_configuration` | Configuration as Code — creates AAP objects from YAML |

> **`community.postgresql` is not required.** Database operations SSH to the report server and run SQL inside the PostgreSQL container via `podman exec psql`. The collection is commented out in `requirements.yml`.

Optional (uncomment in `collections/requirements.yml`):

| Collection | When needed |
|------------|------------|
| `community.vmware` | VMware snapshot support |
| `amazon.aws` | AWS AMI snapshot support |
| `azure.azcollection` | Azure disk snapshot support |
| `ovirt.ovirt` | oVirt/RHV snapshot support |
| `google.cloud` | GCP disk snapshot support |

> **Red Hat Automation Hub note:** `servicenow.itsm` and `infra.aap_configuration` are available from Red Hat Automation Hub. Both have their `source:` pre-configured in `collections/requirements.yml`.

---

## Role Variables

All variables have defaults in `defaults/main.yml`. Override any of them in your playbook `vars:` block, inventory group/host vars, or as extra vars (`-e`).

### Patch Scope

| Variable | Default | Description |
|----------|---------|-------------|
| `patch_mode` | `security` | `all` \| `security` \| `cve` \| `custom` |
| `patch_cve_ids` | `[]` | List of CVE IDs — required when `patch_mode: cve` |
| `patch_package_list` | `[]` | Specific packages/KBs — required when `patch_mode: custom` |
| `patch_exclude_packages` | `[]` | Packages to exclude from all patching |
| `patch_min_severity` | `moderate` | Minimum severity: `critical` \| `important` \| `moderate` \| `low` |

### Reboot

| Variable | Default | Description |
|----------|---------|-------------|
| `patch_allow_reboot` | `true` | Allow reboot when OS signals it is required |
| `patch_force_reboot` | `false` | Reboot unconditionally after patching |
| `patch_reboot_timeout` | `600` | Seconds to wait for host to come back |
| `patch_pre_reboot_delay` | `10` | Seconds to wait before initiating reboot |
| `patch_post_reboot_delay` | `30` | Seconds to wait after reboot before continuing |

### Reporting

| Variable | Default | Description |
|----------|---------|-------------|
| `patch_generate_report` | `true` | Enable report generation |
| `patch_report_formats` | `[html, txt, json]` | Formats to generate |
| `patch_report_tmp_dir` | `/tmp/ansible_patch_reports` | Temp dir on managed host |
| `patch_report_dest_dir` | `~/patch_reports` | Output dir on Ansible controller |
| `patch_report_include_full_package_list` | `false` | Include all installed packages (large) |

### ServiceNow

| Variable | Default | Description |
|----------|---------|-------------|
| `patch_servicenow_enabled` | `false` | Enable ServiceNow integration |
| `patch_servicenow_instance` | `""` | ServiceNow instance URL (e.g. `https://myco.service-now.com`) |
| `patch_servicenow_username` | `""` | ServiceNow username (use Ansible Vault) |
| `patch_servicenow_password` | `""` | ServiceNow password (use Ansible Vault) |
| `patch_servicenow_cr_number` | `""` | Existing CR number to use (leave empty to auto-create) |
| `patch_servicenow_cr_create` | `true` | Auto-create CR if none exists |
| `patch_servicenow_cr_type` | `Standard` | CR type |
| `patch_servicenow_cr_priority` | `3` | CR priority (1=Critical … 4=Low) |
| `patch_servicenow_cr_risk` | `low` | CR risk |
| `patch_servicenow_cr_assignment_group` | `""` | Assignment group |
| `patch_servicenow_enforce_cr_state` | `false` | Fail if CR is not in approved state |
| `patch_servicenow_cr_approved_states` | `[scheduled, implement]` | States considered approved |
| `patch_servicenow_close_cr` | `true` | Close CR after successful patching |
| `patch_servicenow_close_code` | `successful` | Close code |

### Snapshot / Rollback

| Variable | Default | Description |
|----------|---------|-------------|
| `patch_snapshot_provider` | `none` | Enables snapshots when set to a provider: `vmware` \| `aws` \| `azure` \| `gcp` \| `ovirt` \| `aap` \| `none` |
| `patch_rollback_on_failure` | `false` | Trigger rollback automatically on failure |
| `patch_snapshot_cleanup_on_success` | `false` | Delete snapshot after successful patch |
| `patch_vmware_hostname` | `""` | vCenter hostname |
| `patch_vmware_username` | `""` | vCenter username |
| `patch_vmware_password` | `""` | vCenter password |
| `patch_vmware_datacenter` | `""` | Datacenter name |
| `patch_aws_region` | `""` | AWS region |
| `patch_aws_instance_id` | auto | EC2 instance ID (auto-detected via facts) |
| `patch_azure_resource_group` | `""` | Azure resource group |

### Maintenance Window

| Variable | Default | Description |
|----------|---------|-------------|
| `patch_enforce_maintenance_window` | `false` | Fail outside the window |
| `patch_maintenance_window_start` | `02:00` | Window start (HH:MM, host local time) |
| `patch_maintenance_window_end` | `06:00` | Window end |
| `patch_maintenance_window_days` | `[5, 6]` | Days allowed (0=Mon … 6=Sun) |

### Centralised Report Database

| Variable | Default | Description |
|----------|---------|-------------|
| `patch_report_db_enabled` | `true` | Push results to centralised PostgreSQL report server |
| `patch_report_db_host` | `report` | Hostname of the report node (must be in inventory) |
| `patch_report_db_port` | `5432` | PostgreSQL port on the report node |
| `patch_report_db_name` | `patchdb` | Database name |
| `patch_report_db_user` | `patchuser` | Database username |
| `patch_report_db_password` | — | Database password — always use Ansible Vault |
| `patch_cve_scan_enabled` | `true` | Run OS-native CVE scan before and after patching |

### Notifications

| Variable | Default | Description |
|----------|---------|-------------|
| `patch_notify_enabled` | `false` | Send notification on completion |
| `patch_notify_method` | `slack` | `slack` \| `email` \| `webhook` |
| `patch_slack_webhook_url` | `""` | Full Slack webhook URL |
| `patch_slack_channel` | `#patching-notifications` | Slack channel |
| `patch_email_to` | `""` | Recipient email |
| `patch_webhook_url` | `""` | Generic webhook URL |

---

## Quick Start

### 1. Clone and install collections

```bash
git clone https://github.com/cmedeirorh/aap-system-update.git
cd aap-system-update
ansible-galaxy collection install -r collections/requirements.yml
```

### 2. Update the inventory

Edit `inventories/hosts.yml` with your target hosts. The file ships with example groups (`rhel_servers`, `ubuntu_servers`, `windows_servers`, etc.) that you can populate or replace.

### 3. Run a playbook

```bash
# Security patches on all hosts (uses inventories/hosts.yml by default via ansible.cfg)
ansible-playbook playbooks/patch_all_security.yml

# Restrict to a specific host group
ansible-playbook playbooks/patch_all_security.yml -l rhel_servers

# CVE-targeted patching
ansible-playbook playbooks/patch_cve.yml \
  -e "patch_cve_ids=['CVE-2024-1234','CVE-2024-5678']"

# Windows only
ansible-playbook playbooks/patch_windows_only.yml
```

---

## Patch Modes in Depth

### `security` — Security updates only

The default mode. Applies patches flagged as security-related:

- **RHEL/Rocky/Alma**: `dnf --security` — uses RHSA metadata built into repo
- **Ubuntu**: Restricts to the `-security` pocket (`jammy-security`, etc.)
- **Debian**: `apt upgrade safe` — conservative upgrade of security packages
- **SUSE**: `zypper patch --category security`
- **Amazon Linux**: `dnf/yum --security`
- **Windows**: `win_updates` with `SecurityUpdates` and `CriticalUpdates` categories

```yaml
vars:
  patch_mode: security
  patch_min_severity: important   # only critical + important
```

### `all` — All available updates

Applies every available update regardless of type. Use with caution in production.

```yaml
vars:
  patch_mode: all
```

### `cve` — CVE-driven patching

You provide CVE IDs; the role queries vendor APIs to find required packages and installs them.

```yaml
vars:
  patch_mode: cve
  patch_cve_ids:
    - CVE-2024-1234
    - CVE-2024-5678
    - CVE-2024-9101
```

**How CVE resolution works per platform:**

| Platform | API / Method |
|----------|-------------|
| RHEL / Amazon | [Red Hat Security Data API](https://access.redhat.com/labs/securitydataapi) → maps CVE → RHSA advisory → package NVR |
| Ubuntu / Debian | [Ubuntu CVE Tracker API](https://ubuntu.com/security/cves) → packages per release codename |
| SUSE | Native `zypper patch --cve=CVE-YYYY-NNNN` command |
| Windows | [MSRC API](https://api.msrc.microsoft.com/cvrf/v2.0/) → CVE → KB article numbers |
| Fallback | [NIST NVD API](https://nvd.nist.gov/developers/vulnerabilities) — descriptive only, used when vendor APIs don't apply |

> **Tip:** Provide an NIST NVD API key via `patch_nvd_api_key` to avoid rate-limiting. Keys are free at [https://nvd.nist.gov/developers/request-an-api-key](https://nvd.nist.gov/developers/request-an-api-key).

### `custom` — Specific package list

Install or update a hand-picked list of packages/KBs:

```yaml
vars:
  patch_mode: custom
  patch_package_list:
    - openssl
    - kernel
    - glibc
    # Windows: use KB numbers
    # - KB5034765
```

---

## ServiceNow Integration

The role uses the [`servicenow.itsm`](https://github.com/ansible-collections/servicenow.itsm) collection.

### Change Request lifecycle

```
new  →  (manual approval)  →  scheduled  →  implement  →  review  →  closed
 ↑                                             ↑                        ↑
auto-created                            role sets this               role closes
by role                                  before patching            after success
```

### Credential setup

Store credentials in Ansible Vault:

```bash
# Create vault file
ansible-vault create servicenow_creds.yml
```

```yaml
# servicenow_creds.yml content
patch_servicenow_instance: "https://mycompany.service-now.com"
patch_servicenow_username: "ansible-integration"
patch_servicenow_password: "supersecret"
```

```bash
# Run with vault
ansible-playbook playbooks/patch_with_servicenow.yml -e @servicenow_creds.yml --ask-vault-pass
```

### Using an existing Change Request

If you already have an approved CR:

```bash
ansible-playbook playbooks/patch_with_servicenow.yml -e "patch_servicenow_cr_number=CHG0012345"
```

The role will use that CR number for state transitions instead of creating a new one.

### Enforcing CR approval before patching

```yaml
vars:
  patch_servicenow_enforce_cr_state: true
  patch_servicenow_cr_approved_states:
    - scheduled
    - implement
```

With this set, the role queries the CR state and fails if it is not in an approved state, preventing unauthorized patching.

### AAP Credential Type (recommended)

In Ansible Automation Platform, create a custom credential type for ServiceNow:

**Input configuration (YAML):**
```yaml
fields:
  - id: instance
    type: string
    label: ServiceNow Instance URL
  - id: username
    type: string
    label: Username
  - id: password
    type: string
    label: Password
    secret: true
required:
  - instance
  - username
  - password
```

**Injector configuration (YAML):**
```yaml
extra_vars:
  patch_servicenow_instance: !unsafe "{{ instance }}"
  patch_servicenow_username: !unsafe "{{ username }}"
  patch_servicenow_password: !unsafe "{{ password }}"
```

---

## Snapshot and Rollback

### VMware

```yaml
vars:

  patch_snapshot_provider: vmware
  patch_rollback_on_failure: true
  patch_snapshot_cleanup_on_success: false  # keep snapshot 24h post-patch

  patch_vmware_hostname: vcenter.example.com
  patch_vmware_username: "ansible-svc@vsphere.local"
  patch_vmware_password: "{{ vault_vmware_password }}"
  patch_vmware_datacenter: "DC-Primary"
```

Requires the `community.vmware` collection (see `requirements.yml`).

### AWS

```yaml
vars:

  patch_snapshot_provider: aws
  patch_rollback_on_failure: false  # AWS AMI restore requires manual steps

  patch_aws_region: us-east-1
  # patch_aws_instance_id is auto-detected from EC2 facts
```

Requires the `amazon.aws` collection. Note: AWS AMI-based rollback creates instructions for manual restore rather than a fully automated swap.

### Azure

```yaml
vars:

  patch_snapshot_provider: azure

  patch_azure_resource_group: rg-production
  patch_azure_vm_name: "{{ inventory_hostname }}"
```

Requires the `azure.azcollection` collection.

### SUSE Btrfs (native)

On SUSE systems with a Btrfs root filesystem, the role uses `snapper` to create pre-patch snapshots automatically — no additional cloud provider needed. Rollback uses `snapper rollback`.

### Package manager rollback (Linux fallback)

When `patch_snapshot_provider: none` and rollback is triggered:

- **RHEL/Amazon**: `dnf history undo last` reverts the last DNF transaction
- **SUSE**: `snapper rollback` (Btrfs)
- **Debian/Ubuntu**: No native rollback; logs a warning and recommends snapshot-based approach

---

## Centralised Patch Reporting

The repo ships a dedicated `report_server` role that deploys a full reporting stack on a RHEL 9+ host using rootless podman containers managed by systemd Quadlet units.

### Architecture

```
Managed Nodes  ──→  Ansible Controller  ──→  report.example.com
(patch data,                                  ├── nginx (443/tcp)  ← TLS termination
 CVE findings)                                │   └── proxy_pass → Grafana 11 (127.0.0.1:3000)
                                              ├── PostgreSQL 16  (port 5432)
                                              │   └── patchdb database
                                              └── Grafana 11      (127.0.0.1:3000, internal only)
                                                  └── pre-built patch dashboards
```

**nginx** handles TLS termination on port 443 and redirects HTTP (port 80) to HTTPS. Operators supply a Let's Encrypt certificate and private key (base64-encoded) through the AAP survey at setup time. Grafana listens on `127.0.0.1:3000` and is not exposed directly.

**Database access**: Ansible SSHes to the report server and runs SQL inside the PostgreSQL container via `podman exec psql`. No TCP connections are made from AAP or managed nodes directly to the database — the container port is bound to `127.0.0.1` only. This means `community.postgresql` and `psycopg2` are **not** required in the EE.

**PostgreSQL 16** stores all historical data:
- Patch runs — status, kernel before/after, packages updated, run UUID, initiated by
- Updated package list per run
- Available-updates scans — package name and available version per host (populated by the read-only scan template)
- System facts snapshot (JSONB) — OS, architecture, memory, CPU, virtualisation
- CVE findings — pre-patch and post-patch scans with per-CVE `fixed_in_run` flag

**Grafana 11** serves authenticated web dashboards (anonymous access disabled) at `https://<report-host>`. A `patch-reporting` folder is provisioned automatically with:
- Summary stats — total runs, success rate %, CVEs found, CVEs fixed
- Patch activity time series (last 90 days)
- Recent patch runs table (color-coded by status)
- CVE severity bar chart (pre vs post)
- Outstanding CVEs table (not yet remediated)

---

### Report Node System Requirements

The report node must be a **RHEL 9+** host (or compatible RHEL derivative). It is separate from the Ansible controller and managed nodes.

#### Hardware minimums

| Resource | Minimum | Recommended |
|----------|---------|-------------|
| CPU | 2 vCPU | 4 vCPU |
| RAM | 2 GB | 4 GB |
| Disk | 20 GB | 50 GB (grows with history) |
| OS | RHEL 9.0+ | RHEL 9.4+ |

> Disk usage depends on host count and retention. Each patch run writes one row per updated package plus one row per CVE finding. For 100 hosts patched monthly, expect < 1 GB/year.

#### Network requirements

The report node must be reachable from the Ansible controller and from every managed node that pushes results:

| Port | Direction | Purpose |
|------|-----------|---------|
| `22/tcp` | Controller → Report node | Ansible SSH (setup) |
| `5432/tcp` | Managed nodes + Controller → Report node | PostgreSQL (patch data push) |
| `80/tcp` | Operators → Report node | HTTP → HTTPS redirect (nginx) |
| `443/tcp` | Operators → Report node | Grafana HTTPS web UI (nginx TLS termination) |

> Port 3000 (Grafana) is **not** exposed externally. All browser traffic goes through nginx on 443. PostgreSQL port 5432 should be firewalled to only the Ansible controller IP(s). Set `report_allowed_db_sources` in the `report_server` role to enforce this automatically.

#### Software prerequisites

The `report_server` role installs everything needed. The following must be present before running the playbook:

- RHEL 9 subscribed to `rhel-9-for-x86_64-baseos-rpms` and `rhel-9-for-x86_64-appstream-rpms`
- Python 3 (default on RHEL 9)
- SSH access + `sudo`/`become` for the Ansible service account

---

### Variable Storage — Ansible Vault

> **In AAP**: When running via the `System Update | Setup Report Server` job template, passwords are supplied through the built-in survey — no vault file is needed. The instructions below apply to running the playbook from the command line.

All passwords for the report server must be stored in an Ansible Vault file — **never pass them as plaintext on the command line**.

#### Create a vault file for report server credentials

```bash
# Create and encrypt the vault file (you will be prompted for a vault password)
ansible-vault create group_vars/report_servers/vault.yml
```

Add the following content inside the vault file:

```yaml
# group_vars/report_servers/vault.yml  (Ansible Vault encrypted)
vault_report_db_password: "choose-a-strong-password"
vault_grafana_admin_password: "choose-a-strong-password"
```

Pass them to the playbook with `-e report_db_password=... -e report_grafana_admin_password=...` or reference vault vars in a group vars file (see below).

#### Create a vault file for patching credentials (if reporting is enabled)

Managed nodes push patch results to PostgreSQL using the same DB password. Store it where your patching group vars live:

```bash
# For all servers (or use a more specific group)
ansible-vault create group_vars/all/vault.yml
```

```yaml
# group_vars/all/vault.yml  (Ansible Vault encrypted)
vault_report_db_password: "same-password-as-above"
```

Then reference it in your patching playbook or group vars:

```yaml
patch_report_db_password: "{{ vault_report_db_password }}"
```

#### Vault password file (CI/CD and AAP)

For non-interactive execution (CI pipelines, AAP job templates), use a vault password file:

```bash
# Store the vault password in a file not tracked by git
echo "your-vault-password" > ~/.vault_pass
chmod 600 ~/.vault_pass

# Reference it on the command line
ansible-playbook playbooks/setup_report_server.yml --vault-password-file ~/.vault_pass
```

In Ansible Automation Platform, store the vault password as a **Vault** credential type attached to the job template — AAP decrypts vault files automatically at runtime.

---

### Step-by-step: Deploy the Report Node

**Step 1 — Add the report host to inventory**

Edit `inventories/hosts.yml` and add your host under `report_servers`:

```yaml
report_servers:
  hosts:
    report.example.com:
      ansible_user: ansible
      ansible_python_interpreter: /usr/bin/python3
```

**Step 2 — Create the vault file**

> **In AAP**: Skip this step — use the `System Update | Setup Report Server Workflow` instead. The workflow's survey prompts for `report_db_password` and `report_grafana_admin_password` at launch time.

```bash
mkdir -p group_vars/report_servers
ansible-vault create group_vars/report_servers/vault.yml
# Enter: vault_report_db_password and vault_grafana_admin_password
```

**Step 3 — Install collections**

```bash
ansible-galaxy collection install -r collections/requirements.yml
```

**Step 4 — Run the setup playbook**

```bash
ansible-playbook playbooks/setup_report_server.yml \
  --vault-password-file ~/.vault_pass \
  -l report_servers
```

> **Or in AAP**: Launch `System Update | Setup Report Server Workflow` from the AAP UI. The survey will prompt for the PostgreSQL and Grafana admin passwords.

The playbook will:
1. Create a `reporting` system user with linger enabled
2. Install `podman`, pull `postgres:16` and `grafana:11.0.0` images
3. Write Quadlet systemd unit files and start both containers
4. Wait for PostgreSQL to accept connections, then apply the database schema
5. Provision Grafana with the PostgreSQL datasource and patch overview dashboard
6. Install nginx, write the TLS certificate and private key, and configure the reverse proxy
7. Set the `httpd_can_network_connect` SELinux boolean so nginx can reach Grafana on localhost
8. Configure `firewalld` to open ports 80 and 443 and restrict PostgreSQL access

Grafana will be available at `https://<report-host>` on completion. Log in with the `admin` user and the password supplied in the AAP survey.

> **SSL certificate and key**: the AAP survey expects the values **base64-encoded**. Run these commands to generate the strings before launching:
> ```bash
> base64 fullchain.pem | tr -d '\n'   # paste as "SSL Certificate (base64)"
> base64 privkey.pem | tr -d '\n'     # paste as "SSL Private Key (base64)"
> ```

**Step 5 — Configure patching runs to push results**

In `group_vars/all/vars.yml` (non-sensitive settings):

```yaml
# group_vars/all/vars.yml
patch_report_db_enabled: true
patch_report_db_host: report.example.com
patch_report_db_name: patchdb
patch_report_db_user: patchuser
patch_cve_scan_enabled: true
```

In `group_vars/all/vault.yml` (vault-encrypted):

```yaml
# group_vars/all/vault.yml  (created with ansible-vault)
vault_report_db_password: "your-db-password"
```

Add this to your patching playbook `vars:` or reference it via group vars:

```yaml
patch_report_db_password: "{{ vault_report_db_password }}"
```

Every patching run will now:
1. Run an OS-native CVE scan (pre-patch)
2. Apply patches
3. Run the CVE scan again (post-patch)
4. Push host record, patch run, packages, CVE findings, and system facts to PostgreSQL
5. If the report server is unreachable, log a warning — **patching is never aborted by a reporting failure**

---

### Available-Updates Scan (read-only)

The **System Update | Scan for Available Updates** job template runs `playbooks/report_available_updates.yml`. It collects all packages available for update on each managed node using read-only OS commands — **no changes are applied**.

| OS Family | Command used |
|-----------|-------------|
| RHEL / Amazon | `dnf list updates --quiet` |
| Debian / Ubuntu | `apt list --upgradable` (after cache refresh) |
| SUSE | `zypper --non-interactive list-updates` |
| Windows | `win_updates state=searched` |

Results are pushed to the `available_updates` table in the report database when the survey option is enabled. Each scan appends timestamped rows, so Grafana can trend how many updates are outstanding over time per host.

The template has `ask_limit_on_launch: true` — target specific hosts or groups at launch. The DB push survey fields (report server hostname and DB password) are optional; leave them blank to scan without recording.

---

### CVE Scanning

When `patch_cve_scan_enabled: true` (default), the role runs an OS-native CVE scan immediately before and after patching. Results are stored in the report database and surfaced in Grafana.

| OS Family | Tool used |
|-----------|-----------|
| RHEL / Amazon Linux | `dnf updateinfo list cves --security` |
| SUSE | `zypper list-patches --cve` |
| Debian / Ubuntu | `debsecan --format=detail --only-fixed` |
| Windows | `win_updates state=searched` (KB enumeration) |

The scan compares pre- and post-patch findings to mark each CVE as `fixed_in_run`, giving you a clear before/after remediation report in Grafana. CVEs that remain after patching are recorded as `scan_phase=post` with `fixed_in_run=false` so they stay visible until resolved.

### What gets recorded per run

Each patch execution writes the following to the report database:

| Table | What is stored |
|-------|---------------|
| `patch_hosts` | Upserted: hostname, OS family, distribution, version, arch, IP, last seen |
| `patch_runs` | One row: UUID, timestamps, mode, status, reboot flag, kernel before/after, CR number, snapshot provider |
| `patch_packages` | One row per updated package |
| `cve_findings` | One row per CVE per scan phase (pre + post); `fixed_in_run` flag computed from diff |
| `system_facts` | Full JSONB snapshot: memory, CPUs, virtualisation type, Ansible version |
| `available_updates` | One row per available package (populated by the **Scan for Available Updates** template, not by patching runs) |

The `run_uuid` is generated at the start of every patching play using `ansible_date_time.iso8601_micro | to_uuid`, making each run uniquely traceable across all five patch tables.

---

## Reports

Reports are saved on the Ansible controller at `patch_report_dest_dir` (default: `~/patch_reports`), organized by hostname:

```
~/patch_reports/
└── rhel9-web01.example.com/
    └── tmp/
        └── ansible_patch_reports/
            ├── patch_report_rhel9-web01.example.com_20241201T020015Z.html
            ├── patch_report_rhel9-web01.example.com_20241201T020015Z.txt
            └── patch_report_rhel9-web01.example.com_20241201T020015Z.json
```

### HTML report includes

- Color-coded status header with summary stats
- System info (OS, architecture, IP, virtualization)
- Kernel version before/after (highlighted when changed)
- Patch details (mode, severity, duration, initiated by)
- CVE remediation table (when `patch_mode: cve`)
- Updated packages list
- ServiceNow CR summary

### JSON report structure

```json
{
  "pre": {
    "timestamp": "2024-12-01T02:00:15Z",
    "hostname": "rhel9-web01.example.com",
    "os_family": "RedHat",
    "distribution": "RedHat",
    "kernel": "5.14.0-427.13.1.el9_4.x86_64",
    "patch_mode": "security",
    "updates_available": "42",
    "servicenow_cr": "CHG0012345"
  },
  "post": {
    "timestamp": "2024-12-01T02:18:33Z",
    "kernel_before": "5.14.0-427.13.1.el9_4.x86_64",
    "kernel_after":  "5.14.0-503.14.1.el9_5.x86_64",
    "rebooted": true,
    "packages_updated_count": 38,
    "packages_updated": ["kernel", "openssl", "glibc", "..."],
    "status": "success"
  }
}
```

---

## Maintenance Windows

```yaml
vars:
  patch_enforce_maintenance_window: true
  patch_maintenance_window_start: "02:00"
  patch_maintenance_window_end: "06:00"
  patch_maintenance_window_days:
    - 5   # Saturday
    - 6   # Sunday
```

If the play runs outside the window, it fails with a clear message rather than applying patches. Time is compared against the managed host's local time (from `ansible_date_time`).

---

## Tags

You can selectively run parts of the role using Ansible tags:

```bash
# Generate reports only (no patching)
ansible-playbook playbooks/patch_all_security.yml --tags report

# CVE lookup only (dry-run resolution)
ansible-playbook playbooks/patch_cve.yml --tags cve

# Skip ServiceNow integration
ansible-playbook playbooks/patch_all_security.yml --skip-tags servicenow

# Skip snapshot operations
ansible-playbook playbooks/patch_all_security.yml --skip-tags snapshot

# Skip notifications
ansible-playbook playbooks/patch_all_security.yml --skip-tags notify
```

| Tag | Description |
|-----|-------------|
| `always` | Pre-flight checks and fact gathering (always runs) |
| `report` | All report tasks (local files + DB push) |
| `pre_report` | Pre-patch local report only |
| `post_report` | Post-patch local report only |
| `cve_scan` | OS-native CVE scan (pre and/or post patch) |
| `report_db` | Push results to centralised PostgreSQL report server |
| `cve` | CVE ID → package resolution (used with `patch_mode: cve`) |
| `patch` | All patching tasks |
| `rhel` | RHEL-specific patching |
| `debian` | Debian/Ubuntu patching |
| `ubuntu` | Ubuntu patching |
| `suse` | SUSE patching |
| `amazon` | Amazon Linux patching |
| `windows` | Windows patching |
| `servicenow` | All ServiceNow tasks |
| `snapshot` | Snapshot create/cleanup |
| `hooks` | Pre/post patch hook tasks |
| `notify` | Notification tasks |
| `maintenance_window` | Window check only |

---

## Example: Full enterprise workflow

```yaml
- name: Enterprise patching with full integration
  hosts: production_servers
  become: true
  gather_facts: true

  vars:
    # Patch
    patch_mode: security
    patch_min_severity: important
    patch_allow_reboot: true
    patch_generate_report: true
    patch_report_formats: [html, json]

    # ServiceNow
    patch_servicenow_enabled: true
    patch_servicenow_cr_create: true
    patch_servicenow_cr_assignment_group: "Server Operations"
    patch_servicenow_enforce_cr_state: true
    patch_servicenow_close_cr: true

    # VMware Snapshot + auto-rollback
  
    patch_snapshot_provider: vmware
    patch_rollback_on_failure: true
    patch_snapshot_cleanup_on_success: false

    # Maintenance window (Saturday/Sunday 2-6AM)
    patch_enforce_maintenance_window: true
    patch_maintenance_window_start: "02:00"
    patch_maintenance_window_end: "06:00"
    patch_maintenance_window_days: [5, 6]

    # Stop app server before patching
    patch_stop_services:
      - httpd
      - tomcat
    patch_start_services_after_patch:
      - httpd
      - tomcat

    # Notify
    patch_notify_enabled: true
    patch_notify_method: slack
    patch_slack_channel: "#ops-patching"

  roles:
    - role: system_patching
```

---

## Configuration as Code (AAP 2.6+)

The `config_as_code/` folder contains all AAP objects needed to run this automation, defined as YAML and applied via the `infra.aap_configuration` collection. A single dispatch playbook loads every resource file and creates or updates all objects idempotently.

### What gets created

| Resource type | Objects |
|---------------|---------|
| Organizations | `Ansible Product Demos (APD)`, `Default` |
| Credential types | `System Update \| ServiceNow`, `System Update \| VMware Snapshot`, `System Update \| Report Server`, `System Update \| AAP Token` |
| Projects | `System Update \| Automation` (this repo, `main` branch, SCM-on-launch), `Maintenance Validation` |
| Inventories | `System Update \| Managed Hosts` + SCM source from `inventories/hosts.yml`, `Maintenance Validation` (placeholder) |
| Job templates | Security Patching, CVE Patching, Windows Patching, ServiceNow Patching, Snapshot Patching, Setup Report Server, Scan for Available Updates, **ServiceNow Create CR**, **ServiceNow Close CR**, **ITSM Workflow Patching**, 8 Maintenance Validation check templates |
| Workflow job templates | Full Patch Workflow, ServiceNow Patch Workflow, Setup Report Server Workflow, **ITSM Full Patch Workflow**, Maintenance Validation \| Full Validation Workflow |

### Prerequisites

1. **AAP 2.6+** up and running with admin access
2. **`infra.aap_configuration`** collection from Automation Hub:

```bash
ansible-galaxy collection install -r collections/requirements.yml
```

3. **Machine credential** — by default all job templates use `"APD Machine Credential"` as the machine credential. If your machine credential has a different name, override it at dispatch time with `-e machine_credential="Your Credential Name"`. All templates also have `ask_credential_on_launch: true` so additional credentials (ServiceNow, VMware, Report Server) can be selected at runtime.

4. **Vault credential** — if you use Ansible Vault for secrets, create a Vault credential in AAP and attach it to the relevant job templates.

### Run the dispatch playbook

```bash
# From the repo root
ansible-playbook config_as_code/playbook_dispatch.yml \
  -e controller_hostname=https://aap.example.com \
  -e controller_username=admin \
  -e controller_password=your_password \
  -e controller_validate_certs=true
```

Or use environment variables (useful for CI/CD):

```bash
export CONTROLLER_HOST=https://aap.example.com
export CONTROLLER_USERNAME=admin
export CONTROLLER_PASSWORD=your_password
ansible-playbook config_as_code/playbook_dispatch.yml
```

The playbook is fully idempotent — re-running it updates changed fields and creates missing objects without touching anything else.

#### Override defaults

| Variable | Default | Description |
|----------|---------|-------------|
| `aap_organization` | `Ansible Product Demos (APD)` | Organization to create all objects under |
| `machine_credential` | `APD Machine Credential` | Machine credential attached to all job templates |
| `default_inventory` | `Ansible Product Demos Inventory` | Inventory assigned to all job templates |

Override at runtime: `-e aap_organization="My Org" -e machine_credential="My SSH Key" -e default_inventory="My Inventory"`

### Post-apply steps

After the dispatch playbook runs:

1. **Create credential instances** using the new custom credential types in the AAP UI:
   - `System Update | ServiceNow` — instance URL and service account credentials
   - `System Update | VMware Snapshot` — vCenter hostname, username, password, datacenter
   - `System Update | Report Server` — report node hostname and DB password
   - `System Update | AAP Token` — AAP URL and bearer token (only needed for `patch_snapshot_provider: aap`)
2. **Attach credentials** to job templates — select the appropriate credential at launch time (all templates have `ask_credential_on_launch: true`) or attach them permanently in the AAP UI.
3. **Deploy the report server** by launching `System Update | Setup Report Server Workflow` — the workflow syncs the project then runs the setup. The job template survey prompts for the PostgreSQL and Grafana admin passwords at launch.

### File layout

```
config_as_code/
├── playbook_dispatch.yml       # Entry point — loads all files and applies to AAP
├── organizations.yml           # Default org
├── credential_types.yml        # 4 custom credential types
├── projects.yml                # Git project (this repo)
├── inventories.yml             # Inventory + SCM source
├── job_templates.yml           # 7 job templates with surveys
└── workflow_job_templates.yml  # 3 workflow templates
```

### Adding objects

To add a new job template, append it to `job_templates.yml` and re-run the dispatch playbook. The same pattern applies for every resource type. No manual UI clicks needed after the initial credential attachment.

---

## Ansible Automation Platform (AAP) Integration

### Job Template setup

1. **Project**: Point to this repository
2. **Playbook**: Select one from `playbooks/`
3. **Credential types needed**:
   - Machine credential (SSH for Linux, WinRM for Windows)
   - Vault credential (for ServiceNow/VMware passwords)
   - Custom ServiceNow credential type (see [ServiceNow section](#servicenow-integration))
4. **Survey variables** (recommended):
   - `patch_mode` — dropdown: `security | all | cve | custom`
   - `patch_cve_ids` — text field (comma-separated CVE IDs)
   - `patch_allow_reboot` — checkbox
   - `patch_servicenow_enabled` — checkbox

### ITSM Full Patch Workflow

The `System Update | ITSM Full Patch Workflow` delivers a complete ITSM-integrated patching pipeline with a human-in-the-loop approval gate:

```
[Sync Project] ──→ ┐
                    ├──→ [Pre-scan] ──→ [Create CR] ──→ [Approval Gate] ──────────────────────────────────────────────────────────────┐
[Sync Inventory] ──→ ┘                                        │deny                                                                   │
                                                        [Close CR: unsuccessful]          success↓                                    │
                                                                                   [Apply Patches] ──fail──→ [Close CR: unsuccessful]  │
                                                                                         │                                             │
                                                                                   [Post-scan] (always runs)                           │
                                                                                         │                                             │
                                                                                   [Maintenance Validation] (always runs)              │
                                                                                         │                                             │
                                                                                   [Close CR: successful] ◄──────────────────────────-─┘
```

**How it works:**

1. **Pre-scan** — read-only baseline scan pushed to Grafana. No changes are made to hosts.
2. **Create CR** — creates a ServiceNow Change Request with the patch mode, target scope, and a link to the Grafana dashboard. The CR number is exposed via `set_stats` to all downstream nodes automatically.
3. **Approval gate** — workflow pauses for up to 24 hours. The operator reviews pending updates in Grafana, sets the CR to **Scheduled** in ServiceNow, then approves the gate in AAP.
4. **Apply patches** — enforces that the CR is in **Scheduled** state before making any changes. Transitions the CR to **Implement**. Applies patches, runs CVE scan before and after, and pushes results to the report database.
5. **Post-scan** — re-runs the available-updates and CVE scan to confirm remediation. Runs even if the scan fails (always runs).
6. **Maintenance validation** — verifies services are running, checks system health and pending-reboot status. Runs even if post-scan fails.
7. **Close CR** — transitions the CR through review → closed with `successful` or `unsuccessful` close code and a summary pointing to the Grafana dashboard.

**New playbooks:**
- `playbooks/servicenow_create_cr.yml` — creates the CR on `localhost`, accepts all standard `patch_servicenow_cr_*` vars
- `playbooks/servicenow_close_cr.yml` — closes an existing CR on `localhost`, transitions review → closed

**Running the workflow:**
```bash
# Apply via config_as_code (creates all job templates and the workflow in AAP)
ansible-playbook config_as_code/playbook_dispatch.yml \
  -e controller_hostname=https://aap.example.com \
  -e controller_username=admin \
  -e controller_password=secret

# Then launch from the AAP UI:
#  Workflows → System Update | ITSM Full Patch Workflow → Launch
#  Attach: Machine credential + System Update | ServiceNow credential
#  Fill the survey: patch mode, severity, assignment group, services to validate
```

### Workflow template example

A recommended AAP Workflow Template:

```
[Inventory Sync] → [Pre-patch Report Only] → [Manual Approval Gate] → [Apply Patches] → [Post-patch Validation]
```

Configure the Manual Approval Gate node between the report and the actual patching so an operator reviews the pending package list before applying.

---

## Windows WinRM Setup

Before running Windows patching, configure WinRM on target hosts:

```powershell
# Run on each Windows host (as Administrator)
winrm quickconfig
winrm set winrm/config/service/auth '@{Basic="true"}'
winrm set winrm/config/service '@{AllowUnencrypted="true"}'
```

For production, use Kerberos or certificate-based WinRM instead of Basic/unencrypted. See the [Ansible Windows connection guide](https://docs.ansible.com/ansible/latest/os_guide/windows_winrm.html).

---

## Raspberry Pi Notes

Raspberry Pi OS is Debian-based. The role detects it via:
- `ansible_board_name` containing "Raspberry Pi"
- `ansible_architecture` being `aarch64` or `armv7l`

No special configuration is required — it uses the same APT tasks as Debian. Ensure:
- Python 3 is installed: `sudo apt install python3`
- SSH is enabled: `sudo systemctl enable --now ssh`

---

## Troubleshooting

### "Unsupported OS family" error

The role only supports `RedHat`, `Debian`, `Suse`, `Windows`, and `Amazon`. Check `ansible_os_family` on the host:

```bash
ansible myhost -m setup -a "filter=ansible_os_family"
```

### CVE returns no packages

This can happen if:
1. The CVE does not affect the specific OS version
2. The fix has not been released yet
3. The package is already patched

The role logs a warning and continues. Use `--tags cve` to test CVE resolution without patching.

### ServiceNow CR not advancing state

Check that:
1. The CR is not in a terminal state (`closed`, `canceled`)
2. The user has permission to advance CRs in ServiceNow
3. The state transition is allowed by the ServiceNow workflow

Enable ServiceNow debug by setting `ANSIBLE_VERBOSITY=4`.

### WinRM connection refused

```bash
# Test WinRM connectivity
ansible windows_host -m ansible.windows.win_ping
```

Common issues: firewall blocking 5985/5986, WinRM service not started, incorrect auth type.

---

## Repository Structure

```
aap-system-update/
├── ansible.cfg                    # Controller defaults (roles_path, inventory, SSH)
├── collections/
│   └── requirements.yml           # Collection install list
├── inventories/
│   └── hosts.yml                  # Multi-platform host inventory
│                                  #   groups: linux_servers, windows_servers,
│                                  #           report_servers
├── playbooks/
│   ├── patch_all_security.yml          # Security patches — all platforms
│   ├── patch_cve.yml                   # CVE-targeted patching
│   ├── patch_windows_only.yml          # Windows-specific patching
│   ├── patch_with_servicenow.yml       # Full ServiceNow CR lifecycle
│   ├── patch_with_snapshot_rollback.yml  # VMware snapshot + auto-rollback
│   ├── setup_report_server.yml         # Deploy PostgreSQL + Grafana report node
│   └── report_available_updates.yml    # Read-only scan: collect available updates
└── roles/
    ├── report_server/             # Centralised reporting stack
    │   ├── defaults/main.yml      # PostgreSQL, Grafana, network defaults
    │   ├── meta/main.yml          # Galaxy metadata + collection deps
    │   ├── handlers/main.yml      # Systemd user daemon reload, container restarts
    │   ├── files/
    │   │   ├── db_schema.sql      # PostgreSQL schema (IF NOT EXISTS, idempotent)
    │   │   └── grafana/
    │   │       └── patch_overview.json  # Pre-built Grafana dashboard
    │   ├── templates/
    │   │   ├── postgres.container.j2    # Quadlet unit for PostgreSQL 16
    │   │   ├── grafana.container.j2     # Quadlet unit for Grafana 11
    │   │   ├── grafana_datasource.yml.j2  # Grafana PostgreSQL datasource
    │   │   └── nginx.conf.j2            # nginx reverse proxy (TLS termination → Grafana)
    │   └── tasks/
    │       ├── main.yml           # Orchestrator
    │       ├── system_user.yml    # Create reporting user, enable linger
    │       ├── podman_setup.yml   # Install podman, pull images, create volumes
    │       ├── postgres.yml       # Deploy PostgreSQL container via Quadlet
    │       ├── db_schema.yml      # Apply database schema and grants
    │       ├── grafana.yml        # Deploy Grafana container, provision datasource
    │       ├── nginx.yml          # Install nginx, write TLS cert/key, configure proxy
    │       └── firewall.yml       # Open ports 80/443, allow DB sources
    └── system_patching/
        ├── defaults/main.yml      # All configurable defaults
        ├── vars/main.yml          # Internal constants
        ├── handlers/main.yml      # Reboot handlers
        ├── meta/main.yml          # Galaxy metadata + collection deps
        └── tasks/
            ├── main.yml           # Orchestrator — calls all sub-tasks
            ├── assert.yml         # Pre-flight validation
            ├── maintenance_window.yml  # Time window enforcement
            ├── servicenow.yml     # Open / validate CR
            ├── servicenow_implement.yml  # Transition to implement
            ├── servicenow_close.yml  # Close CR on success
            ├── servicenow_fail.yml   # Update CR on failure
            ├── snapshot.yml       # Pre-patch snapshot
            ├── snapshot_cleanup.yml  # Delete snapshot after success
            ├── report_pre.yml     # Collect pre-patch data
            ├── report_post.yml    # Generate reports
            ├── cve_scan.yml       # OS-native CVE scan (pre/post patch)
            ├── report_db_push.yml          # Push patch results to centralised PostgreSQL
            ├── check_available_updates.yml # Read-only: collect available updates per OS
            ├── available_updates_db_push.yml  # Push available-update scan results to DB
            ├── cve_lookup.yml     # CVE → package resolution
            ├── patch_rhel.yml     # RHEL / Rocky / Alma / Oracle / Fedora
            ├── patch_debian.yml   # Ubuntu / Debian / Raspberry Pi
            ├── patch_suse.yml     # SUSE / openSUSE
            ├── patch_amazon.yml   # Amazon Linux 2 and 2023
            ├── patch_windows.yml  # Windows Server
            ├── rollback.yml       # Rollback procedures
            └── notify.yml         # Slack / email / webhook
```

---

## Post-Maintenance Health Checks

After a patching window, kernel update, or reboot it is easy to miss a service that failed to restart, a mount that did not come back, or a kernel that did not update. The `maintenance_validation` role automates that verification step and fails loudly before the next change window begins.

### Check categories

All categories are **disabled by default** — enable only the ones relevant to each host or group.

| Category | What is checked |
|---|---|
| **System / OS** | Uptime (confirms reboot occurred), kernel version, disk free space per mount, pending reboot flag |
| **Services** | systemd units are `active` and `enabled` at boot |
| **Applications** | Process alive (`pgrep`), PID file valid, TCP port listening, HTTP endpoint returns expected status code |
| **Containers / Pods** | podman or docker containers/pods are in `running` state; runtime auto-detected |
| **PostgreSQL** | `pg_isready`, minimum version, required databases exist, optional R/W temp-table test, replication lag |
| **Filesystem** | Required mount points present, LVM volume groups healthy (`vgs`), mdadm RAID not degraded (`/proc/mdstat`) |
| **Log / Journal** | `journalctl -p 3 -b 0` error scan (warn or fail), custom regex pattern scan |

All checks include configurable retry logic (`health_check_retries`, `health_check_delay`) so transient startup delays after a cold reboot don't cause false failures.

### Quick start

```bash
# Run all configured checks against your inventory
ansible-playbook playbooks/maintenance_validation.yml -i inventories/hosts.yml

# Limit to a specific group
ansible-playbook playbooks/maintenance_validation.yml -l rhel_servers

# Minimal — uses all role defaults (all categories disabled; override via group_vars)
ansible-playbook playbooks/maintenance_validation_simple.yml

# Smoke-test locally
ansible-playbook tests/test_maintenance_validation.yml -c local -i localhost,
```

### Key variables

```yaml
# Retry tuning (increase after cold reboots)
health_check_retries: 5
health_check_delay: 10

# Enable categories
health_check_system_enabled: true
health_check_services_enabled: true
health_check_applications_enabled: true
health_check_containers_enabled: true
health_check_postgresql_enabled: true
health_check_filesystem_enabled: true
health_check_log_enabled: true

# System checks
health_check_system_max_uptime_seconds: 3600   # fail if uptime > 1h (proves reboot happened)
health_check_system_expected_kernel: "5.14.0-427.13.1.el9_4.x86_64"
health_check_system_disk_min_free_percent: 15
health_check_system_disk_check_mounts: ["/", "/boot", "/var"]
health_check_system_check_pending_reboot: true

# Service checks
health_check_services:
  - name: nginx
  - name: sshd
  - name: postgresql

# Application checks
health_check_applications:
  - name: API Server
    process: gunicorn
    port: 8000
    url: http://localhost:8000/healthz

# Container checks
health_check_containers:
  - name: my-app
    runtime: podman
  - name: my-pod
    runtime: podman
    type: pod

# PostgreSQL checks
health_check_postgresql_enabled: true
health_check_postgresql_databases: [production_db]
health_check_postgresql_run_rw_test: true
health_check_postgresql_min_version: "16"

# Log checks
health_check_log_journal_errors: true
health_check_log_fail_on_journal_errors: false   # warn only; set true to fail the play
health_check_log_patterns: ["segfault", "OOM killer", "kernel panic"]
```

See [`roles/maintenance_validation/defaults/main.yml`](roles/maintenance_validation/defaults/main.yml) for all variables and their defaults, and [`roles/maintenance_validation/README.md`](roles/maintenance_validation/README.md) for the full check reference.

### AAP integration

The CaC in `config_as_code/` creates 8 survey-driven job templates (one per check category plus a full-check template) and a **Maintenance Validation | Full Validation Workflow** that runs all categories in parallel.

```
Launch workflow
       │
       ├─► Maintenance Validation | System Checks
       ├─► Maintenance Validation | Service Checks
       ├─► Maintenance Validation | Application Checks
       ├─► Maintenance Validation | Container Checks
       ├─► Maintenance Validation | PostgreSQL Checks
       ├─► Maintenance Validation | Filesystem Checks
       └─► Maintenance Validation | Log and Journal Checks
```

Survey answers for list-type variables (services, containers, databases, etc.) are passed as comma-separated strings via `playbooks/maintenance_validation_survey.yml`, which converts them to the YAML lists the role expects.

### Test environment setup

The `setup/` directory contains playbooks that build a local test environment with all the services the checks can verify (nginx, gunicorn, Celery, Redis, PostgreSQL, podman containers):

```bash
ansible-playbook setup/setup_test_env.yml -i localhost, -c local
```

---

## Contributing

1. Fork the repository
2. Create a feature branch: `git checkout -b feature/my-feature`
3. Test with `molecule test` (requires Molecule and Docker)
4. Submit a pull request

---

## License

Apache 2.0

## Author

Maintained by [cmedeiro](https://github.com/cmedeirorh).
