<p align="center"><img src="https://raw.githubusercontent.com/talder/xyOps-Windows-DHCP/refs/heads/main/logo.png" height="108" alt="Logo"/></p>
<h1 align="center">xyOps Windows DHCP</h1>

# xyOps Windows DHCP Plugin

[![Version](https://img.shields.io/badge/version-1.0.0-blue.svg)](https://github.com/talder/xyOps-Windows-DHCP/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![PowerShell](https://img.shields.io/badge/PowerShell-7.0+-blue.svg)](https://github.com/PowerShell/PowerShell)
[![Platform](https://img.shields.io/badge/Platform-Windows-0078D6.svg)](https://www.microsoft.com/windows)

Manage Microsoft Windows DHCP Server directly from xyOps. **6 tools** for managing scopes, leases, and reservations with automated workflows and reporting.

**Input Data Support:** All tools support receiving values from a previous job or bucket, enabling automated DHCP management chained with other xyOps plugins.

**File Output:** List operations automatically generate CSV and Markdown files for reporting and documentation.

## Disclaimer

**USE AT YOUR OWN RISK.** This software is provided "as is", without warranty of any kind, express or implied. The author and contributors are not responsible for any damages, data loss, or other issues that may arise from the use of this software. Always test in non-production environments first.

---

## Table of Contents

- [xyOps Windows DHCP Plugin](#xyops-windows-dhcp-plugin)
  - [Disclaimer](#disclaimer)
  - [Table of Contents](#table-of-contents)
  - [Quick Start](#quick-start)
  - [Installation](#installation)
    - [From xyOps Marketplace](#from-xyops-marketplace)
    - [Manual Installation](#manual-installation)
    - [Prerequisites](#prerequisites)
  - [Tools Overview](#tools-overview)
  - [List All Scopes](#list-all-scopes)
    - [Use Cases](#use-cases)
  - [List All Leases](#list-all-leases)
    - [Use Cases](#use-cases-1)
  - [List Leases Per Scope](#list-leases-per-scope)
    - [Use Cases](#use-cases-2)
  - [Add DHCP Reservation](#add-dhcp-reservation)
    - [Reservation Validation](#reservation-validation)
    - [Use Cases](#use-cases-3)
  - [Update Reservation MAC Address](#update-reservation-mac-address)
    - [Use Cases](#use-cases-4)
  - [Remove DHCP Reservation](#remove-dhcp-reservation)
    - [Use Cases](#use-cases-5)
  - [Input Data (From Previous Job or Bucket)](#input-data-from-previous-job-or-bucket)
    - [How to Use Input Data](#how-to-use-input-data)
    - [Input Data Path Reference](#input-data-path-reference)
    - [Nested Data](#nested-data)
    - [Chaining with Other Plugins](#chaining-with-other-plugins)
  - [Output Data Reference](#output-data-reference)
  - [Workflow Examples](#workflow-examples)
    - [Example 1: Automated Server Provisioning](#example-1-automated-server-provisioning)
    - [Example 2: DHCP Audit and Reporting](#example-2-dhcp-audit-and-reporting)
    - [Example 3: Bulk Reservation Management](#example-3-bulk-reservation-management)
  - [Dependencies](#dependencies)
  - [License](#license)
  - [Author](#author)
  - [Version History](#version-history)
    - [v1.0.0 (2026-02-22)](#v100-2026-02-22)

---

## Quick Start

1. Install the plugin in xyOps (copy to plugins directory or install from Marketplace)
2. This plugin **must run on the DHCP server itself** via xyOps Satellite (requires the DhcpServer PowerShell module)
3. Add the event to any job
4. Select a tool from the dropdown menu
5. Fill in the parameters for the selected tool
6. Run the job

---

## Installation

### From xyOps Marketplace

1. Navigate to xyOps Marketplace
2. Search for "Windows DHCP"
3. Click Install

### Manual Installation

```bash
cd /opt/xyops/plugins
git clone https://github.com/talder/xyOps-Windows-DHCP.git
```

### Prerequisites

This plugin **must run on the Windows DHCP server itself** (via xyOps Satellite). The DhcpServer PowerShell module is required and is available on:

- **Windows Server 2016+** with the DHCP Server role installed
- **Windows 10/11 or Server** with RSAT DHCP Server Tools installed

To install RSAT DHCP Tools:

```powershell
Add-WindowsCapability -Online -Name Rsat.DHCP.Tools~~~~0.0.1.0
```

> **Note:** The DhcpServer module is **not available on Linux or macOS**, even with PowerShell 7 (pwsh) installed.

---

## Tools Overview

| Category | Tool | Description |
|----------|------|-------------|
| **Query** | List All Scopes | List all DHCP scopes with statistics (active leases, free addresses, usage %) |
| | List All Leases | List all DHCP leases across all scopes with state filtering |
| | List Leases Per Scope | List all leases for a specific scope |
| **Management** | Add DHCP Reservation | Create a new DHCP reservation with duplicate checking |
| | Update Reservation MAC Address | Change the MAC address for an existing reservation |
| | Remove DHCP Reservation | Remove an existing DHCP reservation from a scope |

---

## List All Scopes

Lists all DHCP scopes on the server with detailed statistics including active leases, free addresses, and usage percentage.

**Parameters:**

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Include Statistics | Checkbox | On | Include scope statistics (active leases, free addresses, usage percentage) |
| Input Source | Select | Manual Input | Where to get values: Manual or From Previous Job |
| Data Path | Text | - | Dot-notation path to value in previous job output |

**Example Output:**

```json
{
  "tool": "listScopes",
  "success": true,
  "count": 3,
  "scopes": [
    {
      "scopeId": "192.168.1.0",
      "name": "Main Office Network",
      "subnetMask": "255.255.255.0",
      "startRange": "192.168.1.10",
      "endRange": "192.168.1.250",
      "state": "Active",
      "leaseDuration": "8d 0h",
      "activeLeases": 145,
      "freeAddresses": 96,
      "usagePercent": 60.17
    }
  ],
  "generatedFiles": ["dhcp_scopes.csv", "dhcp_scopes.md"],
  "timestamp": "2026-02-22T10:00:00.0000000Z"
}
```

**Generated Files:**
- `dhcp_scopes.csv` — CSV export of all scopes
- `dhcp_scopes.md` — Markdown report with scope details

### Use Cases

- **Capacity Planning:** Monitor DHCP scope usage across the organization
- **Audit Reports:** Generate regular reports of DHCP scope configuration
- **Health Monitoring:** Identify scopes nearing capacity (>80% usage)
- **Documentation:** Maintain up-to-date DHCP scope documentation

---

## List All Leases

Lists all DHCP leases across all scopes with optional filtering by lease state.

**Parameters:**

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Lease State | Select | All | Filter by lease state: All, Active, Inactive, Expired, Reserved |
| Input Source | Select | Manual Input | Where to get values: Manual or From Previous Job |
| Data Path | Text | - | Dot-notation path to value in previous job output |

**Example Output:**

```json
{
  "tool": "listLeases",
  "success": true,
  "count": 287,
  "filter": "Active",
  "leases": [
    {
      "ipAddress": "192.168.1.100",
      "hostname": "WORKSTATION01",
      "macAddress": "00-50-56-C0-00-08",
      "state": "Active",
      "leaseExpiry": "2026-02-28 15:30:45",
      "scopeId": "192.168.1.0"
    }
  ],
  "generatedFiles": ["dhcp_leases.csv", "dhcp_leases.md"],
  "timestamp": "2026-02-22T10:00:00.0000000Z"
}
```

**Generated Files:**
- `dhcp_leases.csv` — CSV export of all leases
- `dhcp_leases.md` — Markdown report with lease details

### Use Cases

- **IP Address Management:** Track which IPs are in use and by which devices
- **Troubleshooting:** Find lease information for specific devices or IPs
- **Compliance:** Generate reports of active DHCP clients for security audits
- **Cleanup:** Identify expired or inactive leases for removal

---

## List Leases Per Scope

Lists all DHCP leases for a specific scope with optional state filtering.

**Parameters:**

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Scope ID | Text | - | Scope ID (subnet address, e.g., `192.168.1.0`) |
| Lease State | Select | All | Filter by lease state: All, Active, Inactive, Expired, Reserved |
| Input Source | Select | Manual Input | Where to get values: Manual or From Previous Job |
| Data Path | Text | - | Dot-notation path to value in previous job output |

**Example Output:**

```json
{
  "tool": "listLeasesPerScope",
  "success": true,
  "scopeId": "192.168.1.0",
  "scopeName": "Main Office Network",
  "count": 145,
  "filter": "ALL",
  "leases": [
    {
      "ipAddress": "192.168.1.100",
      "hostname": "WORKSTATION01",
      "macAddress": "00-50-56-C0-00-08",
      "state": "Active",
      "leaseExpiry": "2026-02-28 15:30:45"
    }
  ],
  "generatedFiles": ["dhcp_leases_scope_192_168_1_0.csv", "dhcp_leases_scope_192_168_1_0.md"],
  "timestamp": "2026-02-22T10:00:00.0000000Z"
}
```

**Generated Files:**
- `dhcp_leases_scope_<scope_id>.csv` — CSV export of scope leases
- `dhcp_leases_scope_<scope_id>.md` — Markdown report with lease details

### Use Cases

- **Scope Analysis:** Analyze lease distribution within a specific scope
- **Capacity Planning:** Determine if a scope needs expansion
- **Network Segmentation:** Track device distribution across network segments
- **Reporting:** Generate scope-specific reports for network teams

---

## Add DHCP Reservation

Creates a new DHCP reservation in a scope. The plugin automatically validates that the IP address is not already reserved before creating the reservation.

**Parameters:**

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Scope ID | Text | - | Scope ID (subnet address, e.g., `192.168.1.0`) |
| IP Address | Text | - | IPv4 address to reserve (e.g., `192.168.1.100`) |
| MAC Address | Text | - | MAC address of the client (e.g., `00-50-56-C0-00-08` or `00:50:56:C0:00:08`) |
| Client Name | Text | - | Hostname or client identifier (e.g., `WORKSTATION01`) |
| Description | Text | - | Optional description for the reservation |
| Reservation Type | Select | Both | `Both` (DHCP and BOOTP), `Dhcp` only, or `Bootp` only |
| Input Source | Select | Manual Input | Where to get values: Manual or From Previous Job |
| Data Path | Text | - | Dot-notation path to value in previous job output |

### Reservation Validation

When creating or updating a reservation, the plugin performs the following validation:

1. **IP Address Validation:** Ensures the IP is a valid IPv4 address
2. **MAC Address Validation:** Validates and normalizes MAC address format
   - Accepts multiple formats: `00-50-56-C0-00-08`, `00:50:56:C0:00:08`, `0050.56C0.0008`, `005056C00008`
   - Validates exactly 12 hexadecimal characters (0-9, A-F)
   - Normalizes to uppercase `XX-XX-XX-XX-XX-XX` format
   - Provides detailed error messages for invalid formats
3. **Scope Validation:** Verifies the scope exists on the DHCP server
4. **Duplicate Check:** Ensures the IP is not already reserved (prevents conflicts)

If any validation fails, the reservation is not created and a detailed error message is returned.

**Example Output:**

```json
{
  "tool": "addReservation",
  "success": true,
  "scopeId": "192.168.1.0",
  "scopeName": "Main Office Network",
  "ipAddress": "192.168.1.100",
  "macAddress": "00-50-56-C0-00-08",
  "clientName": "WORKSTATION01",
  "description": "Production workstation for John Doe",
  "reservationType": "Both",
  "timestamp": "2026-02-22T10:00:00.0000000Z"
}
```

**Input Data Example:**

If you have a previous job that outputs device information:

```json
{
  "devices": [
    {
      "hostname": "WORKSTATION01",
      "mac": "00:50:56:C0:00:08",
      "ip": "192.168.1.100",
      "scope": "192.168.1.0",
      "description": "Production workstation"
    }
  ]
}
```

Set the following parameters:
- Input Source: `From Previous Job`
- For IP Address field, Data Path: `devices.0.ip`
- For MAC Address field, Data Path: `devices.0.mac`
- For Client Name field, Data Path: `devices.0.hostname`
- For Scope ID field, Data Path: `devices.0.scope`
- For Description field, Data Path: `devices.0.description`

### Use Cases

- **Server Provisioning:** Create reservations for new servers during provisioning workflows
- **Network Device Management:** Reserve IPs for network devices (switches, APs, printers)
- **Automated Deployment:** Chain with other plugins to automate infrastructure deployment
- **IP Address Management (IPAM):** Maintain consistent IP-to-MAC mappings

---

## Update Reservation MAC Address

Updates the MAC address for an existing DHCP reservation. This tool removes the old reservation and creates a new one with the updated MAC address. If the update fails, it automatically attempts to restore the original reservation.

**Parameters:**

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Scope ID | Text | - | Scope ID (subnet address, e.g., `192.168.1.0`) |
| IP Address | Text | - | IPv4 address of the reservation to update |
| New MAC Address | Text | - | New MAC address to assign (e.g., `00-50-56-C0-00-09`) |
| Input Source | Select | Manual Input | Where to get values: Manual or From Previous Job |
| Data Path | Text | - | Dot-notation path to value in previous job output |

**Example Output:**

```json
{
  "tool": "updateReservation",
  "success": true,
  "scopeId": "192.168.1.0",
  "scopeName": "Main Office Network",
  "ipAddress": "192.168.1.100",
  "oldMacAddress": "00-50-56-C0-00-08",
  "newMacAddress": "00-50-56-C0-00-09",
  "clientName": "WORKSTATION01",
  "timestamp": "2026-02-22T10:00:00.0000000Z"
}
```

**Rollback Protection:**

If the update fails after removing the old reservation, the plugin automatically attempts to restore the original reservation with the old MAC address. This prevents accidental loss of reservation data.

**Input Data Example:**

If you have asset management data that tracks MAC address changes:

```json
{
  "changes": [
    {
      "hostname": "WORKSTATION01",
      "ipAddress": "192.168.1.100",
      "oldMac": "00:50:56:C0:00:08",
      "newMac": "00:50:56:C0:00:09",
      "scope": "192.168.1.0",
      "reason": "NIC replacement"
    }
  ]
}
```

Set the following parameters:
- Input Source: `From Previous Job`
- For IP Address field, Data Path: `changes.0.ipAddress`
- For New MAC Address field, Data Path: `changes.0.newMac`
- For Scope ID field, Data Path: `changes.0.scope`

### Use Cases

- **Hardware Replacement:** Update MAC address when replacing a network card
- **Device Migration:** Update reservations when moving devices between physical machines
- **Asset Tracking:** Sync DHCP with asset management systems after hardware changes
- **Automated Remediation:** Chain with monitoring to auto-update MAC addresses when mismatches are detected

---

## Remove DHCP Reservation

Removes an existing DHCP reservation from a scope.

**Parameters:**

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Scope ID | Text | - | Scope ID (subnet address, e.g., `192.168.1.0`) |
| IP Address | Text | - | IPv4 address of the reservation to remove |
| Input Source | Select | Manual Input | Where to get values: Manual or From Previous Job |
| Data Path | Text | - | Dot-notation path to value in previous job output |

**Example Output:**

```json
{
  "tool": "removeReservation",
  "success": true,
  "scopeId": "192.168.1.0",
  "scopeName": "Main Office Network",
  "ipAddress": "192.168.1.100",
  "clientName": "WORKSTATION01",
  "macAddress": "00-50-56-C0-00-08",
  "timestamp": "2026-02-22T10:00:00.0000000Z"
}
```

### Use Cases

- **Decommissioning:** Remove reservations when devices are decommissioned
- **IP Reclamation:** Free up reserved IPs that are no longer needed
- **Cleanup Automation:** Automate removal of unused reservations
- **Change Management:** Update reservations by removing old and adding new ones

---

## Input Data (From Previous Job or Bucket)

All tools support receiving input values from a previous job or bucket in your workflow. This enables powerful automation scenarios where DHCP operations are chained with other systems.

### How to Use Input Data

1. In any tool, set **Input Source** to `From Previous Job`
2. For each field that should use input data, specify the **Data Path** using dot notation
3. The Data Path points to a value in the previous job's output

### Input Data Path Reference

The Data Path uses dot notation to navigate JSON structures:

- `fieldName` — Access a top-level field
- `parent.child` — Access a nested field
- `array.0` — Access an array element by index
- `parent.array.0.field` — Combine array and object navigation

### Nested Data

Example input from a previous job:

```json
{
  "servers": [
    {
      "hostname": "SERVER01",
      "network": {
        "mac": "00-50-56-C0-00-01",
        "ip": "192.168.1.10",
        "scope": "192.168.1.0"
      },
      "description": "Web Server"
    },
    {
      "hostname": "SERVER02",
      "network": {
        "mac": "00-50-56-C0-00-02",
        "ip": "192.168.1.11",
        "scope": "192.168.1.0"
      },
      "description": "Database Server"
    }
  ]
}
```

To create a reservation for SERVER01:
- Scope ID Data Path: `servers.0.network.scope`
- IP Address Data Path: `servers.0.network.ip`
- MAC Address Data Path: `servers.0.network.mac`
- Client Name Data Path: `servers.0.hostname`
- Description Data Path: `servers.0.description`

### Chaining with Other Plugins

**Example: NetBox → Windows DHCP**

1. Use NetBox plugin to query devices
2. NetBox outputs device list with IPs, MACs, and names
3. Windows DHCP plugin receives this data
4. Use Data Path to map fields:
   - `data.devices.0.primary_ip4.address` → IP Address
   - `data.devices.0.primary_mac` → MAC Address
   - `data.devices.0.name` → Client Name

**Example: CMDB → Windows DHCP**

1. Query CMDB for new server deployment
2. CMDB outputs server configuration including network details
3. Windows DHCP plugin creates reservations automatically
4. Chain with DNS plugin to create DNS records

---

## Output Data Reference

All tools output structured JSON data that can be used by subsequent jobs in a workflow.

**Common Output Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `tool` | String | Tool that was executed |
| `success` | Boolean | Whether the operation succeeded |
| `timestamp` | String | ISO 8601 timestamp of execution |

**List Scopes Output:**

| Field | Type | Description |
|-------|------|-------------|
| `count` | Number | Number of scopes found |
| `scopes` | Array | Array of scope objects with details |
| `scopes[].scopeId` | String | Scope ID (subnet address) |
| `scopes[].name` | String | Scope name |
| `scopes[].state` | String | Scope state (Active, Inactive) |
| `scopes[].activeLeases` | Number | Number of active leases (if statistics enabled) |
| `scopes[].freeAddresses` | Number | Number of free addresses (if statistics enabled) |
| `scopes[].usagePercent` | Number | Usage percentage (if statistics enabled) |
| `generatedFiles` | Array | List of generated files (CSV, MD) |

**List Leases Output:**

| Field | Type | Description |
|-------|------|-------------|
| `count` | Number | Number of leases found |
| `filter` | String | Filter applied (ALL, Active, etc.) |
| `leases` | Array | Array of lease objects |
| `leases[].ipAddress` | String | IP address of lease |
| `leases[].hostname` | String | Hostname of client |
| `leases[].macAddress` | String | MAC address of client |
| `leases[].state` | String | Lease state |
| `leases[].scopeId` | String | Scope ID |
| `generatedFiles` | Array | List of generated files (CSV, MD) |

**Add Reservation Output:**

| Field | Type | Description |
|-------|------|-------------|
| `scopeId` | String | Scope ID where reservation was created |
| `scopeName` | String | Scope name |
| `ipAddress` | String | Reserved IP address |
| `macAddress` | String | MAC address of reservation |
| `clientName` | String | Client name |
| `description` | String | Reservation description |
| `reservationType` | String | Reservation type (Both, Dhcp, Bootp) |

**Update Reservation Output:**

| Field | Type | Description |
|-------|------|-------------|
| `scopeId` | String | Scope ID where reservation was updated |
| `scopeName` | String | Scope name |
| `ipAddress` | String | IP address of updated reservation |
| `oldMacAddress` | String | Previous MAC address |
| `newMacAddress` | String | New MAC address |
| `clientName` | String | Client name |

**Remove Reservation Output:**

| Field | Type | Description |
|-------|------|-------------|
| `scopeId` | String | Scope ID where reservation was removed |
| `scopeName` | String | Scope name |
| `ipAddress` | String | IP address that was removed |
| `clientName` | String | Client name |
| `macAddress` | String | MAC address that was removed |

---

## Workflow Examples

### Example 1: Automated Server Provisioning

**Scenario:** Automatically create DHCP reservations when new servers are added to NetBox.

**Workflow:**
1. **NetBox Query** — Query NetBox for devices with status "Planned"
2. **Windows DHCP** — Create reservations for each device
   - Input Source: From Previous Job
   - Scope ID Data Path: `data.results.0.site.slug` (map to scope)
   - IP Address Data Path: `data.results.0.primary_ip4.address`
   - MAC Address Data Path: `data.results.0.primary_mac`
   - Client Name Data Path: `data.results.0.name`
3. **Windows DNS** — Create DNS records for each server
4. **Notification** — Send email with provisioning summary

**Benefits:**
- Reduces manual work
- Ensures consistency
- Prevents configuration errors
- Maintains audit trail

### Example 2: DHCP Audit and Reporting

**Scenario:** Generate weekly DHCP utilization reports and alert on high usage.

**Workflow:**
1. **Windows DHCP (List All Scopes)** — Get all scopes with statistics
2. **Data Transform** — Filter scopes with >80% usage
3. **Conditional** — If high-usage scopes found:
   - Generate alert email with scope details
   - Attach CSV and Markdown reports
   - Create ticket in ITSM system

**Benefits:**
- Proactive capacity management
- Automated reporting
- Early warning of capacity issues

### Example 3: Bulk Reservation Management

**Scenario:** Deploy 50 new office workstations with pre-assigned IPs and MAC addresses.

**Workflow:**
1. **File Input** — Load CSV with device information (hostname, MAC, IP, scope)
2. **Loop** — For each device:
   - Windows DHCP (Add Reservation)
   - Input Source: From Previous Job
   - Data paths mapped to CSV columns
3. **Summary Report** — Collect results and generate summary

**Benefits:**
- Bulk operations
- Consistent configuration
- Audit trail of all changes

### Example 4: Hardware Replacement Automation

**Scenario:** Automatically update DHCP reservations when network cards are replaced in servers.

**Workflow:**
1. **Asset Management System** — Query for recent NIC replacements
2. **Windows DHCP (Update Reservation)** — Update MAC addresses
   - Input Source: From Previous Job
   - IP Address Data Path: `devices.0.ipAddress`
   - New MAC Address Data Path: `devices.0.newMac`
   - Scope ID Data Path: `devices.0.scope`
3. **Windows DNS** — Update any hostname records if needed
4. **Notification** — Send confirmation email with change details
5. **Ticket Update** — Update ITSM ticket with completion status

**Benefits:**
- Automated hardware change tracking
- Prevents IP conflicts after hardware replacement
- Maintains accurate DHCP records
- Rollback protection ensures data safety

---

## Dependencies

- **PowerShell:** 7.0 or higher
- **Windows Server:** 2016 or higher (with DHCP Server role)
- **PowerShell Module:** DhcpServer (included with DHCP Server role)
- **Execution Context:** Must run via xyOps Satellite on the DHCP server

---

## License

This project is licensed under the MIT License. See [LICENSE.md](LICENSE.md) for details.

---

## Author

**Tim Alderweireldt**

- GitHub: [@talder](https://github.com/talder)

---

## Version History

### v1.0.0 (2026-02-22)

- Initial release
- **6 tools** for DHCP management:
  - List All Scopes with statistics
  - List All Leases with filtering
  - List Leases Per Scope
  - Add DHCP Reservation with validation
  - Update Reservation MAC Address with rollback protection
  - Remove DHCP Reservation
- Input from Previous Job support for all tools
- CSV and Markdown file output for list operations
- Enhanced MAC address validation with support for multiple formats
- Duplicate reservation checking
- Automatic rollback on failed updates
- Comprehensive documentation with examples and use cases
