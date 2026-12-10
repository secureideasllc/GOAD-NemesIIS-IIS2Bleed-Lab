# GOAD-NemesIIS-IIS2Bleed-Lab

Automated deployment and configuration of an IIS server within Game of Active Directory (GOAD) for researching NemesIIS and IIS2Bleed vulnerabilities.

## Overview

This project extends an existing [GOAD](https://github.com/Orange-Cyberdefense/GOAD) environment by introducing a dedicated Windows Server 2022 IIS server named **OLDTOWN**.

The goal is to provide a repeatable lab environment for researching NemesIIS, IIS2Bleed, and other IIS-related vulnerabilities within an Active Directory environment.

The deployment script leverages Bash, Vagrant, Ansible, and embedded PowerShell to automate server deployment, configuration, verification, and preliminary vulnerability assessment.

## Lab Configuration

| Component | Configuration |
|---|---|
| Hostname | OLDTOWN |
| Vagrant VM | GOAD-SRV04 |
| Inventory Name | srv04 |
| Operating System | Windows Server 2022 |
| Domain | sevenkingdoms.local |
| IP Address | 192.168.56.25 |
| Web Server | IIS 10.0 |
| .NET Framework | 4.8 |
| ASP.NET | 4.8 |
| CPU | 2 vCPUs |
| Memory | 4 GB |

## Features

- Automatic GOAD workspace detection.
- Automatic virtualization provider detection.
- GOAD configuration and inventory validation.
- Detailed dry-run mode.
- Windows Server deployment through Vagrant.
- Automatic network adapter detection.
- Active Directory domain integration.
- IIS and ASP.NET installation.
- Windows security update enumeration.
- Pending restart detection.
- System.Web.dll version enumeration.
- HTTP.sys driver version enumeration.
- HTTP/2 and HTTP/3 negotiation checks.
- Preliminary NemesIIS and IIS2Bleed assessments.
- Color-coded deployment and assessment summary.

## Prerequisites

- An existing GOAD environment.
- A compatible Vagrant virtualization provider.
- Bash.
- Python 3.
- Vagrant.
- Ansible.
- WinRM connectivity.
- iconv.
- base64.
- curl (optional, for HTTP protocol negotiation checks).

### Virtualization Providers

| Provider | Status |
|---|---|
| VirtualBox | Tested against an existing GOAD VM |
| VMware Desktop | Experimental / Untested |
| Hyper-V | Experimental / Untested |
| Proxmox | Not supported |

## Installation

Clone this repository or download the deployment script and place it in the root directory of your existing GOAD installation.

The examples below assume the script is named:

`Setup-GOAD-NemesIIS-IIS2Bleed.sh`

Make the script executable:

```bash
chmod +x Setup-GOAD-NemesIIS-IIS2Bleed.sh
```

## GOAD Configuration

The following GOAD configuration files are required:

```text
GOAD/
├── ad/
│   └── GOAD/
│       └── data/
│           ├── config.json
│           └── inventory
├── workspace/
│   └── <workspace-name>/
│       ├── inventory
│       └── provider/
│           └── Vagrantfile
└── Setup-GOAD-NemesIIS-IIS2Bleed.sh
```

The script validates the required OLDTOWN configuration entries across these files.

If required entries are missing, the script displays the proposed additions and stops. The current version does not automatically modify existing GOAD configuration files.

### Vagrantfile

The following VM definition should be added to the existing boxes array:

```ruby
{
  :name => "GOAD-SRV04",
  :ip => "192.168.56.25",
  :box => "StefanScherer/windows_2022",
  :os => "windows",
  :cpus => 2,
  :mem => 4096
},
```

Ensure that the selected IP address and VM name are not already in use.

### Workspace Inventory

Add the following host entry:

```ini
srv04 ansible_host=192.168.56.25 dns_domain=dc01 dict_key=srv04
```

### GOAD Inventory

Add `srv04` to the following existing inventory groups:

```ini
[domain]
srv04

[server]
srv04

[iis]
srv04

[defender_on]
srv04
```

Do not replace the existing group members.

### GOAD Configuration JSON

Add the following host definition to the existing `lab.hosts` object in `ad/GOAD/data/config.json`:

```json
"srv04": {
    "hostname": "oldtown",
    "type": "server",
    "local_admin_password": "REPLACE_WITH_UNIQUE_PASSWORD",
    "domain": "sevenkingdoms.local",
    "path": "DC=sevenkingdoms,DC=local",
    "use_laps": false,
    "local_groups": {},
    "scripts": [],
    "vulns": [],
    "security": []
}
```

Use a unique lab password and ensure the resulting JSON remains valid.

## Usage

The script supports four execution modes.

### Dry Run

```bash
./Setup-GOAD-NemesIIS-IIS2Bleed.sh --dry-run
```

The dry-run mode displays the planned deployment steps, including:

- GOAD configuration validation.
- Required inventory entries.
- Vagrant commands.
- Ansible playbooks and targeted tasks.
- Windows feature installation requirements.
- Existing server configuration, when available.

This is the default execution mode.

### Install

```bash
./Setup-GOAD-NemesIIS-IIS2Bleed.sh --install
```

The installation mode deploys and configures OLDTOWN, including domain membership, IIS, ASP.NET, and the associated Windows features.

When prompted, type `OLDTOWN` to confirm the installation.

To save the installation output:

```bash
./Setup-GOAD-NemesIIS-IIS2Bleed.sh --install 2>&1 | tee GOAD-Install.log
```

### Verify

```bash
./Setup-GOAD-NemesIIS-IIS2Bleed.sh --verify
```

Verifies the current server configuration without repeating the installation process.

### Assess

```bash
./Setup-GOAD-NemesIIS-IIS2Bleed.sh --assess
```

Collects software versions, installed updates, IIS configuration, and other information relevant to preliminary vulnerability assessment.

### Additional Arguments

| Argument | Description |
|---|---|
| `--root PATH` | Specify the GOAD root directory. |
| `--workspace NAME` | Specify the GOAD workspace. |
| `--provider NAME` | Specify the Vagrant virtualization provider. |
| `--help` | Display available arguments. |

## Installed Windows Features

The script requests the installation of the following Windows features:

| Feature | Description |
|---|---|
| Web-Server | Internet Information Services |
| Web-Asp-Net45 | ASP.NET 4.x |
| Web-Net-Ext45 | .NET Extensibility 4.x |
| Web-Mgmt-Tools | IIS Management Tools |
| Web-Mgmt-Console | IIS Management Console |
| Web-Scripting-Tools | IIS Management Scripts and Tools |

Windows may install additional dependencies as required.

## Vulnerability Assessment

### NemesIIS

The script collects the following information:

- Installed .NET Framework version.
- .NET Framework release number.
- 32-bit and 64-bit System.Web.dll versions.
- ASP.NET installation status.
- Installed Windows updates.
- Pending restart indicators.

### IIS2Bleed

The script collects the following information:

- Windows operating system build.
- HTTP.sys driver version.
- Installed Windows updates.
- HTTP protocol configuration indicators.
- IIS website bindings.
- HTTP/2 and HTTP/3 negotiation results, where supported.

### Assessment Limitations

The vulnerability assessments are preliminary and primarily version-based.

The presence of an older software version does not necessarily establish that a vulnerability is exploitable.

The configured patch thresholds require independent validation against authoritative security advisories.

The script does not execute vulnerability-specific exploits, remove security updates, or automatically restart Windows.

## Final Status Checklist

At the end of execution, the script provides a color-coded summary of the deployment and assessment results.

Example output from an initial installation test:

```text
============================================================
  GOAD / OLDTOWN — FINAL STATUS (--install)
============================================================
[PASS] GOAD configuration
[PASS] Vagrant validation
[INFO] Provider / VM state
[PASS] build.yml
[PASS] ad-servers.yml
[PASS] ad-members.yml
[PASS] WinRM execution
[PASS] Hostname / domain
[WARN] IIS / ASP.NET features
[PASS] IIS service
[PASS] Local HTTP
[INFO] .NET Framework
[INFO] HTTP.sys version
[PASS] Baseline exceptions
[WARN] Restart indicators
[WARN] NemesIIS version assessment
[WARN] IIS2Bleed version assessment
[INFO] HTTP/2 and HTTP/3
[INFO] Active CVE confirmation

Checks: 10 PASS | 4 WARN | 0 FAIL | 5 INFO
============================================================
```

| Status | Description |
|---|---|
| PASS | Check completed successfully. |
| WARN | Additional attention or verification is required. |
| FAIL | A check or operation failed. |
| INFO | Informational result. |

## Standalone PowerShell Version

The current deployment script is designed for use within an existing GOAD environment and includes embedded PowerShell.

If you would like a standalone PowerShell-specific script for deploying and configuring an IIS research server outside of GOAD, feel free to reach out to me.

## Project Status

This project is actively being developed and tested.

### Completed

- [x] GOAD configuration validation.
- [x] Detailed dry-run mode.
- [x] Existing server provisioning.
- [x] Active Directory domain integration.
- [x] IIS and ASP.NET feature installation.
- [x] Windows component version enumeration.
- [x] Pending restart detection.
- [x] Preliminary vulnerability assessment logic.
- [x] Color-coded status summary.

### In Progress / Planned

- [ ] Complete fresh VM deployment testing.
- [ ] Automatic GOAD configuration file modification.
- [ ] VMware and Hyper-V deployment testing.
- [ ] Automatic HTTPS configuration.
- [ ] End-to-end HTTP/2 and HTTP/3 negotiation validation.
- [ ] ASP.NET runtime verification.
- [ ] Independent validation of vulnerability patch thresholds.
- [ ] Vulnerability-specific confirmation checks.
- [ ] Standalone PowerShell deployment script.

## Disclaimer

This project is intended for educational purposes, authorized security testing, and vulnerability research within isolated lab environments.

Do not deploy intentionally outdated or potentially vulnerable systems on production networks or expose them to the public internet.

Back up your existing GOAD configuration and virtual machines before running the deployment script.

## Acknowledgments

- [Orange Cyberdefense](https://github.com/Orange-Cyberdefense)
- [Game of Active Directory (GOAD)](https://github.com/Orange-Cyberdefense/GOAD)

## Author

**Zach Tackett**

Penetration Tester | Security Researcher
