# IP Device Checker

[![CI](https://github.com/MohamedAdel50/ip-device-checker/actions/workflows/ci.yml/badge.svg)](https://github.com/MohamedAdel50/ip-device-checker/actions/workflows/ci.yml)

A PowerShell script that takes a list of devices, pings each one, optionally tests a TCP port,
and tells you which ones are down.

Built for the everyday question in hotel IT: are all the cameras, IP phones, TVs and access points
still on the network, and which ones are not?

## Why not just ping everything

Half the devices in a hotel answer ping and half do not. A camera with ICMP disabled looks dead to
a ping sweep while it is streaming perfectly. So the script checks two things:

- **Ping** tells you the device is alive.
- **TCP port** tells you the service is listening, and catches devices that block ping.

The combination gives four useful answers instead of one useless one.

| Status | Meaning |
| --- | --- |
| `Online` | Ping replied and the port test passed, or no port test was asked for |
| `Port closed` | The device replies to ping but the port is not answering: the device is up, the service is not |
| `Online (ICMP blocked)` | No ping reply, but the port answered. Normal for devices with ping turned off |
| `Offline` | No ping reply and no port answer |
| `Bad address` | The IP or hostname is missing or cannot be used |

## Requirements

- Windows PowerShell 5.1 (the version that ships with Windows) or PowerShell 7 and later.
- No modules to install.
- Permission to reach the devices from the machine you run it on.

## Device list

A CSV file with these columns:

| Column | Required | What it is |
| --- | --- | --- |
| `Name` | yes | What the device is called, as you would say it out loud |
| `IP` | yes | IP address or hostname |
| `Type` | no | Camera, IP phone, IPTV, access point, printer |
| `Port` | no | TCP port for this device. Overrides `-TcpPort` |
| `Location` | no | Room, floor or area |

Example ([`devices.sample.csv`](devices.sample.csv)):

```text
Name,IP,Type,Port,Location
Lobby-Cam-01,192.0.2.11,Camera,554,Sample - lobby
Corridor-Cam-02,192.0.2.12,Camera,554,Sample - corridor
Reception-Phone-01,192.0.2.21,IP phone,5060,Sample - front office
Room-TV-01,192.0.2.31,IPTV,80,Sample - guest room
AP-Floor-02,192.0.2.41,Access point,,Sample - floor 2
```

The addresses in the sample are documentation addresses that are never routed, so the sample
output below is what you get before you put your own devices in.

## Usage

```powershell
# Ping only, default one second timeout
.\Test-DeviceList.ps1 -Path .\devices.sample.csv

# Ping plus a TCP port for every device that does not set its own
.\Test-DeviceList.ps1 -Path .\devices.sample.csv -TcpPort 80

# Slower network, longer timeout, report to a fixed file
.\Test-DeviceList.ps1 -Path .\devices.sample.csv -TimeoutMs 3000 -ReportPath .\down.csv

# No CSV report, just the screen
.\Test-DeviceList.ps1 -Path .\devices.sample.csv -NoReport
```

## Parameters

| Parameter | Default | What it does |
| --- | --- | --- |
| `-Path` | required | Path to the device CSV |
| `-TimeoutMs` | `1000` | Ping and port timeout per device, in milliseconds (100 to 10000) |
| `-TcpPort` | `0` | Port tested on devices without their own `Port` column. `0` skips the port test |
| `-ReportPath` | `device-check-<timestamp>.csv` | Where the CSV report goes |
| `-NoReport` | off | Skip the CSV report |

## Sample output

```text
Device check - 2026-12-11 15:40:02 - 5 device(s)

Name               IP          Type         Location               Status   PingMs PortTest
----               --          ----         --------               ------   ------ --------
Lobby-Cam-01       192.0.2.11  Camera       Sample - lobby         Offline
Corridor-Cam-02    192.0.2.12  Camera       Sample - corridor      Offline
Reception-Phone-01 192.0.2.21  IP phone     Sample - front office  Offline
Room-TV-01         192.0.2.31  IPTV         Sample - guest room    Offline
AP-Floor-02        192.0.2.41  Access point Sample - floor 2       Offline

Summary
  Offline                5

Down: 5 device(s)
  - Lobby-Cam-01 (192.0.2.11) Offline
  ...

Report written to C:\IT\device-check-20261211-154002.csv
```

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Every device answered |
| `1` | At least one device is Offline or has a bad address |
| `2` | The device list could not be read, was empty, or is missing a required column |

The exit code makes it usable from Task Scheduler: run it every morning before the shift starts,
and have the task send a mail or open a window only when the result is not zero.

```powershell
schtasks /create /tn "Device check" /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\IT\Test-DeviceList.ps1 -Path C:\IT\devices.csv -TcpPort 80 -ReportPath C:\IT\reports\daily.csv" /sc daily /st 07:30
```

## Notes from real use

- Some devices answer on a port that is not the one you expect. A camera may have the web page on
  80 and the stream on 554; test whichever one you actually depend on.
- If everything reports `Offline` at once, check the machine you are running from first. A laptop on
  the guest wireless cannot reach the management network.
- Keep the device list in one place and update it when a device is added or removed. A list nobody
  maintains reports the wrong things with great confidence.
- Do not put passwords in the CSV or in the script. This checks reachability, nothing else.

## Licence

MIT. See [LICENSE](LICENSE).
