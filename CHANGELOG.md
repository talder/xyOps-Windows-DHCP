# Changelog

All notable changes to the **xyOps Windows DHCP** plugin will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

---

## [1.0.0] — 2026-02-22

### Added
- Initial release
- **6 tools** for DHCP scope and reservation management
- List all DHCP scopes with statistics (active leases, free addresses, usage percentage)
- List all DHCP leases with filtering by state (active, inactive, expired)
- List leases for a specific scope
- Add DHCP reservation with duplicate IP check and validation
- Update MAC address for existing reservations with rollback protection
- Remove DHCP reservation from scope
- Input from Previous Job support for workflow chaining and automation
- CSV and Markdown file output for all list operations
- IPv4 address and MAC address validation
- Lease expiration time display with human-readable formatting
- Scope state and statistics reporting
- Support for DHCP Failover configurations
- Enhanced MAC address validation with detailed error messages
- Supports multiple MAC address formats (XX-XX-XX-XX-XX-XX, XX:XX:XX:XX:XX:XX, XXXX.XXXX.XXXX, XXXXXXXXXXXX)

### Fixed
- Plugin exit pattern now correctly separates data output from completion message per xyOps Wire Protocol specification
- Removed Unicode arrow characters (→) from descriptions that were causing JSON encoding issues
- Fixed PowerShell parameter set conflicts in Remove-DhcpServerv4Reservation cmdlet calls
- Update and Remove reservation functions now work without "Parameter set cannot be resolved" errors
- xyOps now properly detects job completion without "no job completion received" warnings

### Notes
- Requires PowerShell 7.0+
- Must run on the Windows DHCP server itself (via xyOps Satellite)
- Requires DhcpServer PowerShell module (Windows Server 2016+ with DHCP Server role)
- IPv4 only (IPv6 support planned for future release)
- Not available on Linux or macOS
