#Requires -Version 5.1
<#
.SYNOPSIS
    Checks a list of network devices and reports which ones are down.

.DESCRIPTION
    Reads a CSV list of devices, pings each one, optionally tests a TCP port, then prints a
    table and writes a CSV report.

    Status values:

      Online                 ping replied and the port test passed, or no port test was asked for
      Port closed            the device replied to ping but the TCP port did not answer
      Online (ICMP blocked)  ping did not reply but the TCP port answered, which is normal for
                             devices that have ping disabled
      Offline                no ping reply and no port answer
      Bad address            the address or hostname is missing or could not be used

.PARAMETER Path
    Path to the device CSV. Required columns: Name and IP. Optional columns: Type, Port, Location.

.PARAMETER TimeoutMs
    Ping timeout per device, in milliseconds. Default 1000.

.PARAMETER TcpPort
    TCP port tested on devices that do not set their own Port column. Use 0 to skip the port
    test entirely. Default 0.

.PARAMETER ReportPath
    Where to write the CSV report. Default: device-check-<timestamp>.csv in the current directory.

.PARAMETER NoReport
    Do not write a CSV report.

.EXAMPLE
    .\Test-DeviceList.ps1 -Path .\devices.sample.csv

.EXAMPLE
    .\Test-DeviceList.ps1 -Path .\devices.sample.csv -TcpPort 80 -ReportPath .\down.csv

.NOTES
    The exit code is 1 when at least one device is Offline or has a bad address, so the script
    can be run from Task Scheduler and the result checked there.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Path,

    [ValidateRange(100, 10000)]
    [int]$TimeoutMs = 1000,

    [ValidateRange(0, 65535)]
    [int]$TcpPort = 0,

    [string]$ReportPath,

    [switch]$NoReport
)

function Test-PingAddress {
    param([string]$Address, [int]$Timeout)

    $ping = New-Object System.Net.NetworkInformation.Ping
    try {
        $reply = $ping.Send($Address, $Timeout)
        if ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
            return [pscustomobject]@{ Ok = $true; RoundTripMs = [int]$reply.RoundtripTime; Status = 'Success' }
        }
        return [pscustomobject]@{ Ok = $false; RoundTripMs = $null; Status = [string]$reply.Status }
    }
    catch {
        return [pscustomobject]@{ Ok = $false; RoundTripMs = $null; Status = 'Error' }
    }
    finally {
        $ping.Dispose()
    }
}

function Test-TcpAddress {
    param([string]$Address, [int]$Port, [int]$Timeout)

    if ($Port -le 0) { return $null }

    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $task = $client.ConnectAsync($Address, $Port)
        if (-not $task.Wait($Timeout)) { return $false }
        return [bool]$client.Connected
    }
    catch {
        return $false
    }
    finally {
        $client.Close()
    }
}

if (-not (Test-Path -LiteralPath $Path)) {
    Write-Error "Device list not found: $Path"
    exit 2
}

$devices = @(Import-Csv -LiteralPath $Path)
if ($devices.Count -eq 0) {
    Write-Error "The device list is empty: $Path"
    exit 2
}

$columns = $devices[0].PSObject.Properties.Name
foreach ($required in @('Name', 'IP')) {
    if ($columns -notcontains $required) {
        Write-Error "The device list needs a '$required' column. Columns found: $($columns -join ', ')"
        exit 2
    }
}

$checkedAt = Get-Date
$results = @()

foreach ($device in $devices) {
    $name = $device.Name
    $address = $device.IP
    $type = $device.Type
    $location = $device.Location

    $port = $TcpPort
    if ($device.PSObject.Properties.Name -contains 'Port' -and $device.Port -match '^\d+$') {
        $port = [int]$device.Port
    }

    if ([string]::IsNullOrWhiteSpace($address)) {
        $results += [pscustomobject]@{
            Name = $name; IP = ''; Type = $type; Location = $location
            Status = 'Bad address'; PingMs = $null; PingStatus = 'n/a'; PortTest = 'n/a'; CheckedAt = $checkedAt
        }
        continue
    }

    $ping = Test-PingAddress -Address $address -Timeout $TimeoutMs
    $portOk = Test-TcpAddress -Address $address -Port $port -Timeout $TimeoutMs

    if ($ping.Ok -and ($null -eq $portOk -or $portOk)) {
        $status = 'Online'
    }
    elseif ($ping.Ok -and $portOk -eq $false) {
        $status = 'Port closed'
    }
    elseif (-not $ping.Ok -and $portOk) {
        $status = 'Online (ICMP blocked)'
    }
    else {
        $status = 'Offline'
    }

    $portText = if ($port -gt 0) { "$port" } else { 'n/a' }

    $results += [pscustomobject]@{
        Name = $name
        IP = $address
        Type = $type
        Location = $location
        Status = $status
        PingMs = $ping.RoundTripMs
        PingStatus = $ping.Status
        PortTest = $portText
        CheckedAt = $checkedAt
    }
}

Write-Host ''
Write-Host "Device check - $($checkedAt.ToString('yyyy-MM-dd HH:mm:ss')) - $($results.Count) device(s)" -ForegroundColor Cyan
Write-Host ''

$results | Format-Table Name, IP, Type, Location, Status, PingMs, PortTest -AutoSize |
    Out-String -Width 220 | Write-Host

Write-Host 'Summary' -ForegroundColor Cyan
$results | Group-Object Status | Sort-Object Count -Descending | ForEach-Object {
    $colour = switch ($_.Name) {
        'Online' { 'Green' }
        'Online (ICMP blocked)' { 'Green' }
        'Port closed' { 'Yellow' }
        default { 'Red' }
    }
    Write-Host ("  {0,-22} {1}" -f $_.Name, $_.Count) -ForegroundColor $colour
}

$down = @($results | Where-Object { $_.Status -in @('Offline', 'Bad address') })
if ($down.Count -gt 0) {
    Write-Host ''
    Write-Host "Down: $($down.Count) device(s)" -ForegroundColor Red
    $down | ForEach-Object { Write-Host ("  - {0} ({1}) {2}" -f $_.Name, $_.IP, $_.Status) -ForegroundColor Red }
}

if (-not $NoReport) {
    if ([string]::IsNullOrWhiteSpace($ReportPath)) {
        $ReportPath = Join-Path (Get-Location) ("device-check-{0}.csv" -f $checkedAt.ToString('yyyyMMdd-HHmmss'))
    }
    $results | Export-Csv -LiteralPath $ReportPath -NoTypeInformation -Encoding UTF8
    Write-Host ''
    Write-Host "Report written to $ReportPath" -ForegroundColor Cyan
}

if ($down.Count -gt 0) { exit 1 }
exit 0
