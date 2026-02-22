#requires -Version 7.0
# Copyright (c) 2026 Tim Alderweireldt. All rights reserved.
<#!
xyOps Windows DHCP Event Plugin (PowerShell 7)
Manage Microsoft Windows DHCP Server including:
- List all DHCP scopes with statistics
- List all DHCP leases with filtering
- List leases for a specific scope
- Add DHCP reservations with duplicate check
- Remove DHCP reservations

Requires: Windows DhcpServer PowerShell module (Windows Server 2016+)
Platform: Windows only — must run on the DHCP server itself (via xyOps Satellite)

I/O contract:
- Read one JSON object from STDIN (job), write progress/messages as JSON lines of the
  form: { "xy": 1, ... } to STDOUT.
- On success, emit: { "xy": 1, "code": 0, "data": <result>, "description": "..." }
- On error, emit:   { "xy": 1, "code": <nonzero>, "description": "..." } and exit 1.

Test locally:
  pwsh -NoProfile -ExecutionPolicy Bypass -File .\dhcp.ps1 < job.json
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

#region xyOps Output Helpers

function Write-XY {
  param([hashtable]$Object)
  $payload = [ordered]@{ xy = 1 }
  foreach ($k in $Object.Keys) { $payload[$k] = $Object[$k] }
  [Console]::Out.WriteLine(($payload | ConvertTo-Json -Depth 20 -Compress))
  [Console]::Out.Flush()
}

function Write-XYProgress {
  param([double]$Value, [string]$Status)
  $o = @{ progress = [math]::Round($Value, 4) }
  if ($Status) { $o.status = $Status }
  Write-XY $o
}

function Write-XYSuccess {
  param($Data, [string]$Description, [array]$Files = @())
  # IMPORTANT: xyOps considers a job complete when it sees the 'code' property
  # We must send data/files FIRST, then send completion message with 'code'
  # Reference: xyops/docs/plugins.md line 147
  
  # Step 1: Send data and files (WITHOUT code property)
  $dataOutput = [ordered]@{}
  if ($Data) { $dataOutput.data = $Data }
  if ($Files.Count -gt 0) { $dataOutput.files = $Files }
  if ($dataOutput.Count -gt 0) {
    Write-XY $dataOutput
  }
  
  # Step 2: Send completion message (WITH code property) - MUST BE LAST
  $completionOutput = [ordered]@{ code = 0 }
  if ($Description) { $completionOutput.description = $Description }
  Write-XY $completionOutput
}

function Write-XYError {
  param([int]$Code, [string]$Description)
  # Error completion message with code property
  $errorOutput = [ordered]@{ code = $Code }
  if ($Description) { $errorOutput.description = $Description }
  Write-XY $errorOutput
}

function Read-JobFromStdin {
  $raw = [Console]::In.ReadToEnd()
  if ([string]::IsNullOrWhiteSpace($raw)) { throw 'No job JSON received on STDIN' }
  return $raw | ConvertFrom-Json -ErrorAction Stop
}

function Get-Param {
  param($Params, [string]$Name, $Default = $null)
  if ($Params.PSObject.Properties.Name -contains $Name) { return $Params.$Name }
  return $Default
}

function Get-NestedValue {
  param($Object, [string]$Path)
  if (-not $Path -or ($Path.Trim() -eq '')) { return $Object }
  $cur = $Object
  foreach ($part in $Path.Split('.')) {
    if ($null -eq $cur) { return $null }
    if ($cur -is [System.Collections.IDictionary]) {
      if (-not $cur.Contains($part)) { return $null }
      $cur = $cur[$part]
    }
    else {
      $cur = $cur.PSObject.Properties[$part].Value
    }
  }
  return $cur
}

#endregion

#region DhcpServer Module Check

function Assert-DhcpServerModule {
  # Try to import the module directly (PowerShell 7 compatibility)
  try {
    Import-Module DhcpServer -ErrorAction Stop -WarningAction SilentlyContinue
  }
  catch {
    # Provide detailed error message
    $errorMsg = $_.Exception.Message
    throw (@(
      'Failed to load the DhcpServer PowerShell module.',
      'This plugin requires:',
      '  - Windows Server 2016+ with DHCP Server role installed',
      '  - Or Windows with RSAT DHCP Server Tools installed',
      '  - Must run on Windows (not available on Linux/macOS)',
      '',
      "Error: $errorMsg",
      '',
      'To install RSAT DHCP Tools:',
      '  Add-WindowsCapability -Online -Name Rsat.DHCP.Tools~~~~0.0.1.0'
    ) -join "`n")
  }
  
  # Verify module loaded successfully
  if (-not (Get-Module -Name 'DhcpServer')) {
    throw 'DhcpServer module import appeared to succeed but module is not loaded. Please check module installation.'
  }
}

#endregion

#region Helper Functions

function Format-TimeSpan {
  param($TimeSpan)
  if ($null -eq $TimeSpan) { return 'N/A' }
  if ($TimeSpan.TotalDays -ge 1) {
    return "$([math]::Floor($TimeSpan.TotalDays))d $($TimeSpan.Hours)h"
  }
  if ($TimeSpan.TotalHours -ge 1) {
    return "$([math]::Floor($TimeSpan.TotalHours))h $($TimeSpan.Minutes)m"
  }
  if ($TimeSpan.TotalMinutes -ge 1) {
    return "$([math]::Floor($TimeSpan.TotalMinutes))m $($TimeSpan.Seconds)s"
  }
  return "$($TimeSpan.Seconds)s"
}

function Format-DateTime {
  param($DateTime)
  if ($null -eq $DateTime) { return 'N/A' }
  return $DateTime.ToString('yyyy-MM-dd HH:mm:ss')
}

function Format-MacAddress {
  param([string]$Mac)
  
  if ([string]::IsNullOrWhiteSpace($Mac)) {
    throw "MAC address cannot be empty"
  }
  
  # Remove common separators (-, :, .) and whitespace
  $clean = $Mac -replace '[^0-9A-Fa-f]', ''
  
  # Validate length (must be exactly 12 hex characters)
  if ($clean.Length -ne 12) {
    throw (@(
      "Invalid MAC address: '$Mac'",
      "A MAC address must contain exactly 12 hexadecimal characters (0-9, A-F).",
      "Valid formats:",
      "  - 00-50-56-C0-00-08",
      "  - 00:50:56:C0:00:08",
      "  - 0050.56C0.0008",
      "  - 005056C00008",
      "Found $($clean.Length) hex characters after removing separators."
    ) -join "`n")
  }
  
  # Validate it's all hexadecimal (should be guaranteed by the replace above, but double-check)
  if ($clean -notmatch '^[0-9A-Fa-f]{12}$') {
    throw "Invalid MAC address: '$Mac' contains invalid characters. Only 0-9 and A-F are allowed."
  }
  
  # Normalize to XX-XX-XX-XX-XX-XX format
  return (0..5 | ForEach-Object { $clean.Substring($_ * 2, 2).ToUpper() }) -join '-'
}

function Resolve-InputValue {
  param($Params, $JobInput, [string]$FieldName, [string]$SourceField, [string]$DataPathField)

  $source = Get-Param $Params $SourceField 'manual'
  if ($source -eq 'input') {
    if (-not $JobInput) { throw 'No input data available from previous job' }
    $inputData = if ($JobInput.PSObject.Properties.Name -contains 'data') { $JobInput.data } else { $JobInput }
    $path = Get-Param $Params $DataPathField ''
    $val = Get-NestedValue $inputData $path
    if ($null -eq $val) { throw "Data path '$path' not found in input data" }
    return [string]$val
  }

  return Get-Param $Params $FieldName ''
}

function Get-BracketedValue {
  param([string]$Value)
  # Extract value from brackets in format "Display Text [Value]"
  if ($Value -match '\[([^\]]+)\]') {
    return $Matches[1]
  }
  return $Value
}

#endregion

#region Tool: List All Scopes

function Invoke-ListScopes {
  param($Params, $JobInput)

  Write-XYProgress 0.10 'Retrieving DHCP scopes...'

  $includeStats = if ($Params.PSObject.Properties.Name -contains 'includeStatistics') { [bool]$Params.includeStatistics } else { $true }

  # Get all scopes
  $scopes = @(Get-DhcpServerv4Scope -ErrorAction Stop)

  Write-XYProgress 0.40 "Found $($scopes.Count) scope(s)"

  # Build results
  $rows = @()
  $outputItems = @()
  $idx = 0

  foreach ($scope in $scopes) {
    $idx++
    Write-XYProgress (0.40 + (0.40 * $idx / $scopes.Count)) "Processing scope $($scope.ScopeId)..."

    $stats = $null
    if ($includeStats) {
      try {
        $stats = Get-DhcpServerv4ScopeStatistics -ScopeId $scope.ScopeId -ErrorAction Stop
      }
      catch {
        # If statistics fail, continue without them
      }
    }

    $usagePercent = if ($stats -and $stats.InUse -gt 0 -and $stats.Free -ge 0) {
      [math]::Round(($stats.InUse / ($stats.InUse + $stats.Free)) * 100, 2)
    } else { 0 }

    $state = $scope.State.ToString()
    $leaseDuration = Format-TimeSpan $scope.LeaseDuration

    if ($includeStats -and $stats) {
      $rows += ,@($idx, $scope.ScopeId, $scope.Name, $scope.SubnetMask, $scope.StartRange, $scope.EndRange, $state, $leaseDuration, $stats.InUse, $stats.Free, "$usagePercent%")
    }
    else {
      $rows += ,@($idx, $scope.ScopeId, $scope.Name, $scope.SubnetMask, $scope.StartRange, $scope.EndRange, $state, $leaseDuration)
    }

    $item = [pscustomobject]@{
      scopeId      = $scope.ScopeId.ToString()
      name         = $scope.Name
      subnetMask   = $scope.SubnetMask.ToString()
      startRange   = $scope.StartRange.ToString()
      endRange     = $scope.EndRange.ToString()
      state        = $state
      leaseDuration = $leaseDuration
    }

    if ($includeStats -and $stats) {
      $item | Add-Member -NotePropertyName 'activeLeases' -NotePropertyValue $stats.InUse
      $item | Add-Member -NotePropertyName 'freeAddresses' -NotePropertyValue $stats.Free
      $item | Add-Member -NotePropertyName 'usagePercent' -NotePropertyValue $usagePercent
    }

    $outputItems += $item
  }

  Write-XYProgress 0.85 'Generating output...'

  # Display table
  if ($includeStats) {
    Write-XY @{ table = @{
      title   = "DHCP Scopes"
      header  = @('#', 'Scope ID', 'Name', 'Subnet Mask', 'Start Range', 'End Range', 'State', 'Lease Duration', 'Active', 'Free', 'Usage')
      rows    = $rows
      caption = "Found $($scopes.Count) scope(s)"
    } }
  }
  else {
    Write-XY @{ table = @{
      title   = "DHCP Scopes"
      header  = @('#', 'Scope ID', 'Name', 'Subnet Mask', 'Start Range', 'End Range', 'State', 'Lease Duration')
      rows    = $rows
      caption = "Found $($scopes.Count) scope(s)"
    } }
  }

  # Generate files
  $generatedFiles = @()
  $baseName = "dhcp_scopes"
  $timestamp = [datetime]::UtcNow.ToString('o')

  # CSV
  $csvFileName = "$baseName.csv"
  $csvPath = Join-Path (Get-Location).Path $csvFileName
  if ($outputItems.Count -gt 0) {
    $outputItems | Export-Csv -Path $csvPath -NoTypeInformation -Encoding utf8NoBOM -Force
    if ((Test-Path $csvPath) -and ((Get-Item $csvPath).Length -gt 0)) {
      $generatedFiles += $csvFileName
    }
  }

  # Markdown
  $mdFileName = "$baseName.md"
  $mdPath = Join-Path (Get-Location).Path $mdFileName
  $mdLines = @()
  $mdLines += "# DHCP Scopes"
  $mdLines += ''
  $mdLines += "- **Total Scopes:** $($scopes.Count)"
  $mdLines += "- **Timestamp:** $timestamp"
  $mdLines += ''

  if ($includeStats) {
    $mdLines += '| # | Scope ID | Name | Subnet Mask | Start Range | End Range | State | Lease Duration | Active | Free | Usage |'
    $mdLines += '|---|----------|------|-------------|-------------|-----------|-------|----------------|--------|------|-------|'
    $mdIdx = 0
    foreach ($item in $outputItems) {
      $mdIdx++
      $mdLines += "| $mdIdx | $($item.scopeId) | $($item.name) | $($item.subnetMask) | $($item.startRange) | $($item.endRange) | $($item.state) | $($item.leaseDuration) | $($item.activeLeases) | $($item.freeAddresses) | $($item.usagePercent)% |"
    }
  }
  else {
    $mdLines += '| # | Scope ID | Name | Subnet Mask | Start Range | End Range | State | Lease Duration |'
    $mdLines += '|---|----------|------|-------------|-------------|-----------|-------|----------------|'
    $mdIdx = 0
    foreach ($item in $outputItems) {
      $mdIdx++
      $mdLines += "| $mdIdx | $($item.scopeId) | $($item.name) | $($item.subnetMask) | $($item.startRange) | $($item.endRange) | $($item.state) | $($item.leaseDuration) |"
    }
  }

  if ($mdLines.Count -gt 0) {
    ($mdLines -join "`n") | Out-File -FilePath $mdPath -Encoding utf8NoBOM -Force
    if ((Test-Path $mdPath) -and ((Get-Item $mdPath).Length -gt 0)) {
      $generatedFiles += $mdFileName
    }
  }

  Write-XYProgress 0.95 'Finalizing...'

  [pscustomobject]@{
    tool           = 'listScopes'
    success        = $true
    count          = $scopes.Count
    scopes         = $outputItems
    generatedFiles = $generatedFiles
    timestamp      = $timestamp
  }
}

#endregion

#region Tool: List All Leases

function Invoke-ListLeases {
  param($Params, $JobInput)

  Write-XYProgress 0.10 'Retrieving DHCP leases...'

  $leaseStateFilter = (Get-Param $Params 'leaseState' 'ALL').ToUpper()

  # Get all scopes first
  $scopes = @(Get-DhcpServerv4Scope -ErrorAction Stop)
  Write-XYProgress 0.20 "Found $($scopes.Count) scope(s), retrieving leases..."

  $allLeases = @()
  $scopeIdx = 0
  foreach ($scope in $scopes) {
    $scopeIdx++
    Write-XYProgress (0.20 + (0.50 * $scopeIdx / $scopes.Count)) "Retrieving leases from scope $($scope.ScopeId)..."
    try {
      $leases = @(Get-DhcpServerv4Lease -ScopeId $scope.ScopeId -ErrorAction Stop)
      $allLeases += $leases
    }
    catch {
      # Continue if a scope has no leases or fails
    }
  }

  Write-XYProgress 0.70 "Retrieved $($allLeases.Count) total lease(s)"

  # Filter by state
  if ($leaseStateFilter -ne 'ALL') {
    $allLeases = @($allLeases | Where-Object { $_.AddressState -eq $leaseStateFilter })
    Write-XYProgress 0.75 "Filtered to $($allLeases.Count) lease(s) with state: $leaseStateFilter"
  }

  # Build results
  $rows = @()
  $outputItems = @()
  $idx = 0

  foreach ($lease in $allLeases) {
    $idx++
    $expiryStr = if ($lease.LeaseExpiryTime) { Format-DateTime $lease.LeaseExpiryTime } else { 'N/A' }
    $mac = if ($lease.ClientId) { $lease.ClientId.ToString() } else { 'N/A' }
    $hostname = if ($lease.HostName) { $lease.HostName } else { '' }

    $rows += ,@($idx, $lease.IPAddress, $hostname, $mac, $lease.AddressState, $expiryStr, $lease.ScopeId)

    $outputItems += [pscustomobject]@{
      ipAddress    = $lease.IPAddress.ToString()
      hostname     = $hostname
      macAddress   = $mac
      state        = $lease.AddressState.ToString()
      leaseExpiry  = $expiryStr
      scopeId      = $lease.ScopeId.ToString()
    }
  }

  Write-XYProgress 0.85 'Generating output...'

  # Display table
  Write-XY @{ table = @{
    title   = "DHCP Leases"
    header  = @('#', 'IP Address', 'Hostname', 'MAC Address', 'State', 'Lease Expiry', 'Scope ID')
    rows    = $rows
    caption = "Found $($allLeases.Count) lease(s)"
  } }

  # Generate files
  $generatedFiles = @()
  $baseName = "dhcp_leases"
  $timestamp = [datetime]::UtcNow.ToString('o')

  # CSV
  $csvFileName = "$baseName.csv"
  $csvPath = Join-Path (Get-Location).Path $csvFileName
  if ($outputItems.Count -gt 0) {
    $outputItems | Export-Csv -Path $csvPath -NoTypeInformation -Encoding utf8NoBOM -Force
    if ((Test-Path $csvPath) -and ((Get-Item $csvPath).Length -gt 0)) {
      $generatedFiles += $csvFileName
    }
  }

  # Markdown
  $mdFileName = "$baseName.md"
  $mdPath = Join-Path (Get-Location).Path $mdFileName
  $mdLines = @()
  $mdLines += "# DHCP Leases"
  $mdLines += ''
  $mdLines += "- **Total Leases:** $($allLeases.Count)"
  $mdLines += "- **Filter:** $leaseStateFilter"
  $mdLines += "- **Timestamp:** $timestamp"
  $mdLines += ''
  $mdLines += '| # | IP Address | Hostname | MAC Address | State | Lease Expiry | Scope ID |'
  $mdLines += '|---|------------|----------|-------------|-------|--------------|----------|'
  $mdIdx = 0
  foreach ($item in $outputItems) {
    $mdIdx++
    $mdLines += "| $mdIdx | $($item.ipAddress) | $($item.hostname) | $($item.macAddress) | $($item.state) | $($item.leaseExpiry) | $($item.scopeId) |"
  }

  if ($mdLines.Count -gt 0) {
    ($mdLines -join "`n") | Out-File -FilePath $mdPath -Encoding utf8NoBOM -Force
    if ((Test-Path $mdPath) -and ((Get-Item $mdPath).Length -gt 0)) {
      $generatedFiles += $mdFileName
    }
  }

  Write-XYProgress 0.95 'Finalizing...'

  [pscustomobject]@{
    tool           = 'listLeases'
    success        = $true
    count          = $allLeases.Count
    filter         = $leaseStateFilter
    leases         = $outputItems
    generatedFiles = $generatedFiles
    timestamp      = $timestamp
  }
}

#endregion

#region Tool: List Leases Per Scope

function Invoke-ListLeasesPerScope {
  param($Params, $JobInput)

  Write-XYProgress 0.10 'Validating parameters...'

  $scopeId = (Resolve-InputValue $Params $JobInput 'scopeId' 'inputSource' 'dataPath').Trim()
  $leaseStateFilter = (Get-Param $Params 'leaseState' 'ALL').ToUpper()

  if (-not $scopeId) { throw 'Scope ID is required' }

  # Validate scope exists
  try {
    $scope = Get-DhcpServerv4Scope -ScopeId $scopeId -ErrorAction Stop
  }
  catch {
    throw "Scope '$scopeId' not found on this DHCP server"
  }

  Write-XYProgress 0.30 "Retrieving leases from scope $scopeId..."

  $leases = @(Get-DhcpServerv4Lease -ScopeId $scopeId -ErrorAction Stop)

  Write-XYProgress 0.60 "Retrieved $($leases.Count) lease(s)"

  # Filter by state
  if ($leaseStateFilter -ne 'ALL') {
    $leases = @($leases | Where-Object { $_.AddressState -eq $leaseStateFilter })
    Write-XYProgress 0.65 "Filtered to $($leases.Count) lease(s) with state: $leaseStateFilter"
  }

  # Build results
  $rows = @()
  $outputItems = @()
  $idx = 0

  foreach ($lease in $leases) {
    $idx++
    $expiryStr = if ($lease.LeaseExpiryTime) { Format-DateTime $lease.LeaseExpiryTime } else { 'N/A' }
    $mac = if ($lease.ClientId) { $lease.ClientId.ToString() } else { 'N/A' }
    $hostname = if ($lease.HostName) { $lease.HostName } else { '' }

    $rows += ,@($idx, $lease.IPAddress, $hostname, $mac, $lease.AddressState, $expiryStr)

    $outputItems += [pscustomobject]@{
      ipAddress    = $lease.IPAddress.ToString()
      hostname     = $hostname
      macAddress   = $mac
      state        = $lease.AddressState.ToString()
      leaseExpiry  = $expiryStr
    }
  }

  Write-XYProgress 0.75 'Generating output...'

  # Display table
  Write-XY @{ table = @{
    title   = "DHCP Leases — Scope $scopeId"
    header  = @('#', 'IP Address', 'Hostname', 'MAC Address', 'State', 'Lease Expiry')
    rows    = $rows
    caption = "Found $($leases.Count) lease(s) in scope $scopeId"
  } }

  # Generate files
  $generatedFiles = @()
  $baseName = "dhcp_leases_scope_$($scopeId -replace '[^a-zA-Z0-9._-]', '_')"
  $timestamp = [datetime]::UtcNow.ToString('o')

  # CSV
  $csvFileName = "$baseName.csv"
  $csvPath = Join-Path (Get-Location).Path $csvFileName
  if ($outputItems.Count -gt 0) {
    $outputItems | Export-Csv -Path $csvPath -NoTypeInformation -Encoding utf8NoBOM -Force
    if ((Test-Path $csvPath) -and ((Get-Item $csvPath).Length -gt 0)) {
      $generatedFiles += $csvFileName
    }
  }

  # Markdown
  $mdFileName = "$baseName.md"
  $mdPath = Join-Path (Get-Location).Path $mdFileName
  $mdLines = @()
  $mdLines += "# DHCP Leases — Scope $scopeId"
  $mdLines += ''
  $mdLines += "- **Scope:** $scopeId ($($scope.Name))"
  $mdLines += "- **Total Leases:** $($leases.Count)"
  $mdLines += "- **Filter:** $leaseStateFilter"
  $mdLines += "- **Timestamp:** $timestamp"
  $mdLines += ''
  $mdLines += '| # | IP Address | Hostname | MAC Address | State | Lease Expiry |'
  $mdLines += '|---|------------|----------|-------------|-------|--------------|'
  $mdIdx = 0
  foreach ($item in $outputItems) {
    $mdIdx++
    $mdLines += "| $mdIdx | $($item.ipAddress) | $($item.hostname) | $($item.macAddress) | $($item.state) | $($item.leaseExpiry) |"
  }

  if ($mdLines.Count -gt 0) {
    ($mdLines -join "`n") | Out-File -FilePath $mdPath -Encoding utf8NoBOM -Force
    if ((Test-Path $mdPath) -and ((Get-Item $mdPath).Length -gt 0)) {
      $generatedFiles += $mdFileName
    }
  }

  Write-XYProgress 0.95 'Finalizing...'

  [pscustomobject]@{
    tool           = 'listLeasesPerScope'
    success        = $true
    scopeId        = $scopeId
    scopeName      = $scope.Name
    count          = $leases.Count
    filter         = $leaseStateFilter
    leases         = $outputItems
    generatedFiles = $generatedFiles
    timestamp      = $timestamp
  }
}

#endregion

#region Tool: Add DHCP Reservation

function Invoke-AddReservation {
  param($Params, $JobInput)

  Write-XYProgress 0.10 'Validating parameters...'

  $scopeId = (Resolve-InputValue $Params $JobInput 'scopeId' 'inputSource' 'dataPath').Trim()
  $ipAddress = (Resolve-InputValue $Params $JobInput 'ipAddress' 'inputSource' 'dataPath').Trim()
  $macAddress = (Resolve-InputValue $Params $JobInput 'macAddress' 'inputSource' 'dataPath').Trim()
  $clientName = (Resolve-InputValue $Params $JobInput 'clientName' 'inputSource' 'dataPath').Trim()
  $description = (Resolve-InputValue $Params $JobInput 'description' 'inputSource' 'dataPath').Trim()
  $reservationType = Get-BracketedValue (Get-Param $Params 'reservationType' 'Both')

  if (-not $scopeId) { throw 'Scope ID is required' }
  if (-not $ipAddress) { throw 'IP Address is required' }
  if (-not $macAddress) { throw 'MAC Address is required' }
  if (-not $clientName) { throw 'Client Name is required' }

  # Validate IP address
  $parsedIP = $null
  if (-not [System.Net.IPAddress]::TryParse($ipAddress, [ref]$parsedIP)) {
    throw "Invalid IP address: $ipAddress"
  }
  if ($parsedIP.AddressFamily -ne 'InterNetwork') {
    throw "Only IPv4 addresses are supported, got: $ipAddress"
  }

  # Validate and normalize MAC address
  try {
    $macAddress = Format-MacAddress $macAddress
  }
  catch {
    throw $_.Exception.Message
  }

  # Validate scope exists
  try {
    $scope = Get-DhcpServerv4Scope -ScopeId $scopeId -ErrorAction Stop
  }
  catch {
    throw "Scope '$scopeId' not found on this DHCP server"
  }

  Write-XYProgress 0.30 'Checking for existing reservation...'

  # Check if IP is already reserved
  try {
    # Get all reservations in scope to check if IP already exists
    $allReservations = Get-DhcpServerv4Reservation -ScopeId $scopeId -ErrorAction Stop
    $existing = $allReservations | Where-Object { $_.IPAddress.ToString() -eq $ipAddress }
    if ($existing) {
      throw (@(
        "RESERVATION ALREADY EXISTS",
        "The IP address $ipAddress is already reserved in scope $scopeId.",
        "",
        "Current reservation details:",
        "  - Client Name: $($existing.Name)",
        "  - MAC Address: $($existing.ClientId)",
        "  - Type: $($existing.Type)",
        $(if ($existing.Description) { "  - Description: $($existing.Description)" } else { "" }),
        "",
        "To update this reservation, use the 'Update Reservation MAC Address' tool or remove it first."
      ) -join "`n")
    }
  }
  catch {
    if ($_.Exception.Message -like "*RESERVATION ALREADY EXISTS*") {
      throw $_
    }
    # If error is something else, continue (scope might be empty)
  }

  Write-XY @{ table = @{
    title  = 'Reservation Details'
    header = @('Property', 'Value')
    rows   = @(
      @('Scope ID', $scopeId),
      @('Scope Name', $scope.Name),
      @('IP Address', $ipAddress),
      @('MAC Address', $macAddress),
      @('Client Name', $clientName),
      @('Description', $(if ($description) { $description } else { '(none)' })),
      @('Type', $reservationType)
    )
    caption = ''
  } }

  Write-XYProgress 0.50 "Creating reservation for $ipAddress..."

  $addParams = @{
    ScopeId     = $scopeId
    IPAddress   = $ipAddress
    ClientId    = $macAddress
    Name        = $clientName
    Type        = $reservationType
    ErrorAction = 'Stop'
  }
  if ($description) {
    $addParams.Description = $description
  }

  try {
    Add-DhcpServerv4Reservation @addParams
  }
  catch {
    $errorMsg = $_.Exception.Message
    # Check if error indicates reservation already exists
    if ($errorMsg -like "*already*" -or $errorMsg -like "*exist*" -or $errorMsg -like "*ClientID*") {
      throw (@(
        "RESERVATION ALREADY EXISTS",
        "Failed to create reservation for IP $ipAddress in scope $scopeId.",
        "",
        "This usually means:",
        "  - The IP address is already reserved to another MAC address",
        "  - The MAC address is already reserved to another IP address",
        "",
        "Use the 'List Leases Per Scope' or 'Update Reservation MAC Address' tool to manage existing reservations.",
        "",
        "Original error: $errorMsg"
      ) -join "`n")
    }
    else {
      throw "Failed to create DHCP reservation: $errorMsg"
    }
  }

  Write-XYProgress 0.80 'Reservation created successfully'

  # Verify reservation was created (optional validation)
  $newReservation = $null
  try {
    # Get all reservations for the scope and find ours
    $allReservations = Get-DhcpServerv4Reservation -ScopeId $scopeId -ErrorAction Stop
    $newReservation = $allReservations | Where-Object { $_.IPAddress.ToString() -eq $ipAddress }
  }
  catch {
    # Verification failed but reservation was created, so continue
    Write-XYProgress 0.85 'Reservation created (verification skipped)'
  }

  Write-XY @{ table = @{
    title   = 'Result'
    header  = @('Property', 'Value')
    rows    = @(
      @('IP Address', $ipAddress),
      @('MAC Address', $macAddress),
      @('Client Name', $clientName),
      @('Scope', "$scopeId ($($scope.Name))"),
      @('Type', $reservationType),
      @('Status', 'Created')
    )
    caption = 'DHCP reservation created successfully'
  } }

  Write-XYProgress 0.95 'Finalizing...'

  [pscustomobject]@{
    tool             = 'addReservation'
    success          = $true
    scopeId          = $scopeId
    scopeName        = $scope.Name
    ipAddress        = $ipAddress
    macAddress       = $macAddress
    clientName       = $clientName
    description      = $description
    reservationType  = $reservationType
    timestamp        = [datetime]::UtcNow.ToString('o')
  }
}

#endregion

#region Tool: Update Reservation MAC Address

function Invoke-UpdateReservation {
  param($Params, $JobInput)

  Write-XYProgress 0.10 'Validating parameters...'

  $scopeId = (Resolve-InputValue $Params $JobInput 'scopeId' 'inputSource' 'dataPath').Trim()
  $ipAddress = (Resolve-InputValue $Params $JobInput 'ipAddress' 'inputSource' 'dataPath').Trim()
  $newMacAddress = (Resolve-InputValue $Params $JobInput 'newMacAddress' 'inputSource' 'dataPath').Trim()

  if (-not $scopeId) { throw 'Scope ID is required' }
  if (-not $ipAddress) { throw 'IP Address is required' }
  if (-not $newMacAddress) { throw 'New MAC Address is required' }

  # Validate IP address
  $parsedIP = $null
  if (-not [System.Net.IPAddress]::TryParse($ipAddress, [ref]$parsedIP)) {
    throw "Invalid IP address: $ipAddress"
  }

  # Validate and normalize MAC address
  try {
    $newMacAddress = Format-MacAddress $newMacAddress
  }
  catch {
    throw $_.Exception.Message
  }

  # Validate scope exists
  try {
    $scope = Get-DhcpServerv4Scope -ScopeId $scopeId -ErrorAction Stop
  }
  catch {
    throw "Scope '$scopeId' not found on this DHCP server"
  }

  Write-XYProgress 0.30 'Checking for existing reservation...'

  # Get existing reservation
  $allReservations = Get-DhcpServerv4Reservation -ScopeId $scopeId -ErrorAction Stop
  $existingReservation = $allReservations | Where-Object { $_.IPAddress.ToString() -eq $ipAddress }
  
  if (-not $existingReservation) {
    throw "Reservation for IP address $ipAddress not found in scope $scopeId. Use 'Add DHCP Reservation' to create a new reservation."
  }

  $oldMacAddress = $existingReservation.ClientId.ToString()
  $clientName = $existingReservation.Name
  $description = $existingReservation.Description
  $reservationType = $existingReservation.Type.ToString()

  Write-XY @{ table = @{
    title  = 'Reservation Update'
    header = @('Property', 'Current Value', 'New Value')
    rows   = @(
      @('Scope ID', $scopeId, $scopeId),
      @('Scope Name', $scope.Name, $scope.Name),
      @('IP Address', $ipAddress, $ipAddress),
      @('MAC Address', $oldMacAddress, $newMacAddress),
      @('Client Name', $clientName, $clientName),
      @('Type', $reservationType, $reservationType)
    )
    caption = 'The MAC address will be updated for this reservation'
  } }

  Write-XYProgress 0.50 "Updating MAC address for $ipAddress..."

  # Remove old reservation (use IPAddress only, not ScopeId - parameter set conflict)
  try {
    Remove-DhcpServerv4Reservation -IPAddress $ipAddress -ErrorAction Stop
    Write-XYProgress 0.60 'Old reservation removed'
  }
  catch {
    throw "Failed to remove existing reservation: $($_.Exception.Message)"
  }

  # Add new reservation with new MAC
  try {
    $addParams = @{
      ScopeId     = $scopeId
      IPAddress   = $ipAddress
      ClientId    = $newMacAddress
      Name        = $clientName
      Type        = $reservationType
      ErrorAction = 'Stop'
    }
    if ($description) {
      $addParams.Description = $description
    }

    Add-DhcpServerv4Reservation @addParams
    Write-XYProgress 0.80 'New reservation created with updated MAC address'
  }
  catch {
    # Try to restore old reservation if new one fails
    Write-XYProgress 0.75 'Failed to create new reservation, attempting to restore...'
    try {
      $restoreParams = @{
        ScopeId     = $scopeId
        IPAddress   = $ipAddress
        ClientId    = $oldMacAddress
        Name        = $clientName
        Type        = $reservationType
        ErrorAction = 'Stop'
      }
      if ($description) {
        $restoreParams.Description = $description
      }
      Add-DhcpServerv4Reservation @restoreParams
      throw "Failed to update MAC address. Original reservation has been restored. Error: $($_.Exception.Message)"
    }
    catch {
      throw "CRITICAL: Failed to update and unable to restore original reservation. Manual intervention required. Error: $($_.Exception.Message)"
    }
  }

  Write-XY @{ table = @{
    title   = 'Result'
    header  = @('Property', 'Value')
    rows    = @(
      @('IP Address', $ipAddress),
      @('Old MAC Address', $oldMacAddress),
      @('New MAC Address', $newMacAddress),
      @('Client Name', $clientName),
      @('Scope', "$scopeId ($($scope.Name))"),
      @('Status', 'Updated')
    )
    caption = 'DHCP reservation MAC address updated successfully'
  } }

  Write-XYProgress 0.95 'Finalizing...'

  [pscustomobject]@{
    tool          = 'updateReservation'
    success       = $true
    scopeId       = $scopeId
    scopeName     = $scope.Name
    ipAddress     = $ipAddress
    oldMacAddress = $oldMacAddress
    newMacAddress = $newMacAddress
    clientName    = $clientName
    timestamp     = [datetime]::UtcNow.ToString('o')
  }
}

#endregion

#region Tool: Remove DHCP Reservation

function Invoke-RemoveReservation {
  param($Params, $JobInput)

  Write-XYProgress 0.10 'Validating parameters...'

  $scopeId = (Resolve-InputValue $Params $JobInput 'scopeId' 'inputSource' 'dataPath').Trim()
  $ipAddress = (Resolve-InputValue $Params $JobInput 'ipAddress' 'inputSource' 'dataPath').Trim()

  if (-not $scopeId) { throw 'Scope ID is required' }
  if (-not $ipAddress) { throw 'IP Address is required' }

  # Validate IP address
  $parsedIP = $null
  if (-not [System.Net.IPAddress]::TryParse($ipAddress, [ref]$parsedIP)) {
    throw "Invalid IP address: $ipAddress"
  }

  # Validate scope exists
  try {
    $scope = Get-DhcpServerv4Scope -ScopeId $scopeId -ErrorAction Stop
  }
  catch {
    throw "Scope '$scopeId' not found on this DHCP server"
  }

  Write-XYProgress 0.30 'Checking for existing reservation...'

  # Check if reservation exists (get all for scope then filter)
  try {
    $allReservations = Get-DhcpServerv4Reservation -ScopeId $scopeId -ErrorAction Stop
    $reservation = $allReservations | Where-Object { $_.IPAddress.ToString() -eq $ipAddress }
    if (-not $reservation) {
      throw "Reservation for IP address $ipAddress not found in scope $scopeId"
    }
  }
  catch {
    throw "Reservation for IP address $ipAddress not found in scope $scopeId. $($_.Exception.Message)"
  }

  Write-XY @{ table = @{
    title  = 'Reservation to Remove'
    header = @('Property', 'Value')
    rows   = @(
      @('Scope ID', $scopeId),
      @('Scope Name', $scope.Name),
      @('IP Address', $ipAddress),
      @('MAC Address', $reservation.ClientId),
      @('Client Name', $reservation.Name),
      @('Description', $(if ($reservation.Description) { $reservation.Description } else { '(none)' }))
    )
    caption = ''
  } }

  Write-XYProgress 0.50 "Removing reservation for $ipAddress..."

  # Remove reservation (use IPAddress only, not ScopeId - parameter set conflict)
  Remove-DhcpServerv4Reservation -IPAddress $ipAddress -ErrorAction Stop

  Write-XYProgress 0.80 'Reservation removed successfully'

  Write-XY @{ table = @{
    title   = 'Result'
    header  = @('Property', 'Value')
    rows    = @(
      @('IP Address', $ipAddress),
      @('Client Name', $reservation.Name),
      @('Scope', "$scopeId ($($scope.Name))"),
      @('Status', 'Removed')
    )
    caption = 'DHCP reservation removed successfully'
  } }

  Write-XYProgress 0.95 'Finalizing...'

  [pscustomobject]@{
    tool       = 'removeReservation'
    success    = $true
    scopeId    = $scopeId
    scopeName  = $scope.Name
    ipAddress  = $ipAddress
    clientName = $reservation.Name
    macAddress = $reservation.ClientId.ToString()
    timestamp  = [datetime]::UtcNow.ToString('o')
  }
}

#endregion

#region Main Entry Point

try {
  $job    = Read-JobFromStdin
  $Params = $job.params

  # Event plugin STDIN: cwd and input are top-level properties
  $Cwd = if ($job.PSObject.Properties.Name -contains 'cwd') { $job.cwd } else { $null }
  if ($Cwd -and (Test-Path $Cwd -PathType Container)) { Set-Location $Cwd }

  # Resolve job input from the previous workflow step
  $JobInput = $null
  if ($job.PSObject.Properties.Name -contains 'input') {
    $JobInput = $job.input
  }

  Write-XYProgress 0.02 'Initializing Windows DHCP plugin...'

  # Verify DhcpServer module
  Assert-DhcpServerModule

  # Dispatch to the selected tool
  $tool = (Get-Param $Params 'tool' '').ToLower()

  $result = switch ($tool) {
    'listscopes'          { Invoke-ListScopes          -Params $Params -JobInput $JobInput }
    'listleases'          { Invoke-ListLeases          -Params $Params -JobInput $JobInput }
    'listleasesperscope'  { Invoke-ListLeasesPerScope  -Params $Params -JobInput $JobInput }
    'addreservation'      { Invoke-AddReservation      -Params $Params -JobInput $JobInput }
    'updatereservation'   { Invoke-UpdateReservation   -Params $Params -JobInput $JobInput }
    'removereservation'   { Invoke-RemoveReservation   -Params $Params -JobInput $JobInput }
    default               { throw "Unknown tool: '$tool'. Expected: listScopes, listLeases, listLeasesPerScope, addReservation, updateReservation, removeReservation" }
  }

  # Collect generated files (from list tools)
  $filesArray = @()
  if ($result.PSObject.Properties['generatedFiles'] -and $result.generatedFiles) {
    $filesArray = @($result.generatedFiles)
  }

  Write-XYSuccess -Data $result -Files $filesArray -Description $(switch ($tool) {
    'listscopes'          { "Found $($result.count) DHCP scope(s)" }
    'listleases'          { "Found $($result.count) DHCP lease(s)" }
    'listleasesperscope'  { "Found $($result.count) lease(s) in scope $($result.scopeId)" }
    'addreservation'      { "Created reservation: $($result.ipAddress) for $($result.clientName) in scope $($result.scopeId)" }
    'updatereservation'   { "Updated MAC address: $($result.ipAddress) (Old: $($result.oldMacAddress) -> New: $($result.newMacAddress))" }
    'removereservation'   { "Removed reservation: $($result.ipAddress) from scope $($result.scopeId)" }
  })
  exit 0
}
catch {
  Write-XYError -Code 1 -Description $_.Exception.Message
  exit 1
}

#endregion
