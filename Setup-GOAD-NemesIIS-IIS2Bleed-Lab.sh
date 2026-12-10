#!/usr/bin/env bash
set -euo pipefail
mode=--dry-run
root=$PWD
summary_rows=()
record(){ summary_rows+=("$1|$2|$3"); }
finish(){
  local rc=$? row status label detail color reset=''
  trap - EXIT
  printf '\n============================================================\n  GOAD / OLDTOWN — FINAL STATUS (%s)\n============================================================\n' "$mode"
  for row in "${summary_rows[@]}"; do
    IFS='|' read -r status label detail <<< "$row"
    color=''; reset=''
    if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
      reset=$'\033[0m'
      case "$status" in PASS) color=$'\033[32m';; WARN) color=$'\033[33m';; FAIL) color=$'\033[31m';; *) color=$'\033[36m';; esac
    fi
    printf '%s[%-4s]%s %-27s %s\n' "$color" "$status" "$reset" "$label" "$detail"
  done
  if ((rc)); then printf '[FAIL] Script exited with code %s; review output above.\n' "$rc"; fi
  local pass=0 warn=0 fail=0 info=0
  for row in "${summary_rows[@]}"; do
    case "${row%%|*}" in PASS) pass=$((pass+1));; WARN) warn=$((warn+1));; FAIL) fail=$((fail+1));; *) info=$((info+1));; esac
  done
  printf 'Checks: %s PASS | %s WARN | %s FAIL | %s INFO\n' "$pass" "$warn" "$fail" "$info"
  printf '============================================================\n'
  exit "$rc"
}

workspace=''
requested=''
while (($#)); do
  case "$1" in
    --dry-run|--install|--verify|--assess) mode=$1; shift;;
    --root|--workspace|--provider) [[ $# -ge 2 && $2 != --* ]] || { echo "Missing value for $1" >&2; exit 2; }; case "$1" in --root) root=$2;; --workspace) workspace=$2;; --provider) requested=$2;; esac; shift 2;;
    --help) echo 'Usage: bash Setup-GOAD-NemesIIS-IIS2Bleed-Lab.sh [--dry-run|--install|--verify|--assess] [--root PATH] [--workspace NAME] [--provider virtualbox|vmware_desktop|hyperv]'; exit 0;;
    *) echo "Unknown argument: $1" >&2; exit 2;;
  esac
done
trap finish EXIT
root=$(realpath "$root")
[[ $requested != vmware ]] || requested=vmware_desktop
if [[ -z $workspace ]]; then
  candidates=()
  for path in "$root"/workspace/*; do
    [[ -f $path/provider/Vagrantfile && -f $path/inventory ]] || continue
    name=${path##*/}
    [[ -z $requested || $name == *-"$requested" || ( $requested == vmware_desktop && $name == *-vmware ) ]] || continue
    candidates+=("$name")
  done
  if ((${#candidates[@]} != 1)); then printf 'Select --workspace explicitly. Candidates: %s\n' "${candidates[@]:-none}" >&2; exit 2; fi
  workspace=${candidates[0]}
fi
[[ $workspace != */* && $workspace != . && $workspace != .. ]] || exit 2
provider="$root/workspace/$workspace/provider"
case "$workspace" in
  *-virtualbox) detected=virtualbox;;
  *-vmware|*-vmware_desktop) detected=vmware_desktop;;
  *-hyperv) detected=hyperv;;
  *) detected='';;
esac
backend=${requested:-$detected}
[[ -z $detected || $backend == "$detected" ]] || { echo 'Provider conflicts with workspace name' >&2; exit 2; }
case "$backend" in virtualbox|vmware_desktop|hyperv) ;; *) echo 'Unsupported or unknown provider; select a Vagrant provider explicitly. Proxmox is not supported.' >&2; exit 2;; esac
printf '[WORKSPACE] %s\n[PROVIDER] %s\n' "$workspace" "$backend"
wi="$root/workspace/$workspace/inventory"
gi="$root/ad/GOAD/data/inventory"
json="$root/ad/GOAD/data/config.json"
run(){ printf '[COMMAND]'; printf ' %q' "$@"; printf '\n'; "$@"; }
plan(){ printf '[PLAN]'; printf ' %q' "$@"; printf '\n'; }
echo "=== $mode : OLDTOWN / NemesIIS / IIS2Bleed ==="
for cmd in python3 vagrant ansible-inventory ansible-playbook iconv base64; do command -v "$cmd" >/dev/null || { echo "Missing $cmd" >&2; exit 1; }; echo "[PASS] $cmd"; done
case "$backend" in
 virtualbox) command -v VBoxManage >/dev/null || { echo 'VBoxManage missing'; exit 1; };;
 vmware_desktop) vagrant plugin list | grep -q '^vagrant-vmware-desktop ' || { echo 'VMware Vagrant plugin missing'; exit 1; };;
 hyperv) echo '[NOTICE] Hyper-V requires a compatible Windows Vagrant host and working Ansible connectivity.';;
esac
for f in "$provider/Vagrantfile" "$wi" "$gi" "$json"; do [[ -f $f ]] || { echo "Missing $f" >&2; exit 1; }; echo "[FILE] $f"; done
# Audit existing configuration; missing entries are reported, not silently rewritten.
python3 - "$provider/Vagrantfile" "$wi" "$gi" "$json" <<'PYTHON'
import sys,json,re
from pathlib import Path
v,w,g,j=[Path(p).read_text() for p in sys.argv[1:]]
missing=[]
def check(ok,label,addition):
    print(('[EXISTS] ' if ok else '[WOULD ADD] ')+label)
    if not ok: print(addition); missing.append(label)
check('GOAD-SRV04' in v,'Vagrantfile VM','{:name => "GOAD-SRV04", :ip => "192.168.56.25", :box => "StefanScherer/windows_2022", :os => "windows", :cpus => 2, :mem => 4096},')
check(bool(re.search(r'^srv04\s+.*ansible_host=192\.168\.56\.25\b',w,re.M)),'workspace inventory','+ srv04 ansible_host=192.168.56.25 dns_domain=dc01 dict_key=srv04')
for group in ('domain','server','iis','defender_on'):
    m=re.search(r'^\['+group+r'\][ \t]*\n([^\[]*)',g,re.M)
    check(bool(m and re.search(r'^srv04(?:\s|$)',m[1],re.M)),f'GOAD inventory [{group}]',f'[{group}]\n+ srv04')
try:
    config=json.loads(j); hosts=config.get('lab',config)['hosts']
except (ValueError,KeyError,TypeError) as e: sys.exit('Invalid GOAD JSON structure: '+str(e))
h=hosts.get('srv04')
check(isinstance(h,dict) and h.get('hostname','').lower()=='oldtown' and h.get('domain')=='sevenkingdoms.local','JSON host definition',json.dumps({'srv04':{'hostname':'oldtown','type':'server','domain':'sevenkingdoms.local','path':'DC=sevenkingdoms,DC=local','local_admin_password':'[REDACTED: supply unique lab password]','use_laps':False,'local_groups':{},'scripts':[],'vulns':[],'security':[]}},indent=2))
if missing: print('[BLOCKER] Configuration editing is not implemented; manually review and add missing entries before installation.'); sys.exit(3)
print('[SKIP] No configuration edits or backups required for existing entries.')
PYTHON
record PASS "GOAD configuration" "Required entries present"
cd "$provider"
run vagrant validate
record PASS "Vagrant validation" "Configuration accepted"
for statefile in "$provider/.vagrant/machines/GOAD-SRV04/"*/id; do
  [[ -s $statefile ]] || continue
  actual=$(basename "$(dirname "$statefile")")
  [[ $actual == "$backend" ]] || { echo "Existing VM uses $actual, not $backend; refusing to proceed" >&2; exit 1; }
done
status=$(vagrant status GOAD-SRV04 --machine-readable)

state=$(printf '%s\n' "$status" | awk -F, '$2=="GOAD-SRV04" && $3=="state" {s=$4} END {print s}')
echo "[INITIAL VM STATE] ${state:-unknown}"
record INFO "Initial VM state" "$backend / ${state:-unknown}"
domain_adapter=${GOAD_DOMAIN_ADAPTER:-}
nat_adapter=${GOAD_NAT_ADAPTER:-}
resolve_adapters(){
if [[ $state == running && ( -z $domain_adapter || -z $nat_adapter ) ]]; then
  probe=$(vagrant winrm GOAD-SRV04 -c 'powershell.exe -NoProfile -Command "Get-NetIPAddress -AddressFamily IPv4 | Select-Object IPAddress,InterfaceAlias | ConvertTo-Json -Compress"')
  adapters=$(printf '%s\n' "$probe" | python3 -c 'import sys,json; s=sys.stdin.read(); a=s.find("[{" ); b=s.rfind("}]"); d=json.loads(s[a:b+2]); matches=[x["InterfaceAlias"] for x in d if x["IPAddress"]=="192.168.56.25"]; nat=[x["InterfaceAlias"] for x in d if x["IPAddress"]=="10.0.2.15"]; print((matches[0] if len(matches)==1 else "")+"|"+(nat[0] if len(nat)==1 else ""))') || adapters='|'
  domain_adapter=${domain_adapter:-${adapters%%|*}}
  nat_adapter=${nat_adapter:-${adapters#*|}}
fi
if [[ -z $domain_adapter || -z $nat_adapter || $domain_adapter == "$nat_adapter" ]]; then
  echo '[NOTICE] Adapter names unresolved; detection requires a running guest. Explicit overrides are supported.'
  [[ $mode != --install || $state != running ]] || exit 3
fi
}
resolve_adapters
extra_json=$(python3 -c 'import json,sys; print(json.dumps(dict(domain_adapter=sys.argv[1],nat_adapter=sys.argv[2],two_adapters="true")))' "$domain_adapter" "$nat_adapter")
printf '[ADAPTERS] Domain=%s NAT=%s\n' "${domain_adapter:-unresolved}" "${nat_adapter:-unresolved}"
cd "$root/ansible"
args=(-i "$gi" -i "$wi")
echo '[CHECK] Effective inventory groups for srv04'
groups=$(ansible-inventory "${args[@]}" --list | python3 -c 'import json,sys; d=json.load(sys.stdin); print(":".join(k for k,v in d.items() if isinstance(v,dict) and "srv04" in v.get("hosts",[])))')
echo "[GROUPS] $groups"
for play in build.yml ad-servers.yml ad-members.yml; do
  extra=(); [[ $play == ad-servers.yml ]] || extra=(-e "$extra_json")
  plan ansible-playbook "${args[@]}" "$play" --limit srv04 "${extra[@]}"
  echo '[CHECK] Targeted playbook tasks (static listing; runtime conditions may differ)'
  ansible-playbook "${args[@]}" "$play" --limit srv04 "${extra[@]}" --list-tasks | python3 -c 'import sys,re; keep=True; groups=set(sys.argv[1].split(":")) | {"all"}
for line in sys.stdin:
    m=re.search(r"play #\d+ \(([^)]+)\)",line)
    if m: keep=bool(set(m[1].split(":")) & groups)
    if keep: print(line,end="")' "$groups"
done
plan vagrant up GOAD-SRV04 --provider="$backend"
echo '[PLAN] Windows feature request: Web-Server Web-Asp-Net45 Web-Net-Ext45 Web-Mgmt-Tools Web-Mgmt-Console Web-Scripting-Tools'
echo '[PLAN] Windows may select additional dependencies. No patch removal or exploit execution.'
if [[ $mode != --install ]]; then record INFO "Ansible provisioning" "Not executed in $mode"; fi
if [[ $mode == --install ]]; then
  [[ $state == running || $state == not_created || $state == poweroff || $state == saved || $state == aborted ]] || { echo "[BLOCKER] Unexpected VM state: $state"; exit 3; }
  echo '[NOTICE] Existing GOAD playbooks can change Windows settings; inspect listed tasks first. Confirm isolated lab and backups.'
  read -r -p 'Type OLDTOWN to proceed: ' confirm; [[ $confirm == OLDTOWN ]] || exit 1
  cd "$provider"; run vagrant up GOAD-SRV04 --provider="$backend"
  state=running
  resolve_adapters
  extra_json=$(python3 -c 'import json,sys; print(json.dumps(dict(domain_adapter=sys.argv[1],nat_adapter=sys.argv[2],two_adapters="true")))' "$domain_adapter" "$nat_adapter")
  record PASS "VM startup" "Vagrant up completed"
  printf '[ADAPTERS] Domain=%s NAT=%s\n' "$domain_adapter" "$nat_adapter"
  cd "$root/ansible"
  run ansible-playbook "${args[@]}" build.yml --limit srv04 -e "$extra_json"
  record PASS "build.yml" "Completed"
  run ansible-playbook "${args[@]}" ad-servers.yml --limit srv04
  record PASS "ad-servers.yml" "Completed"
  run ansible-playbook "${args[@]}" ad-members.yml --limit srv04 -e "$extra_json"
  record PASS "ad-members.yml" "Completed"
elif [[ $state != running ]]; then
  record WARN "Windows baseline" "Not checked: VM not running"
  echo '[SKIP] Windows baseline unavailable: VM not running. No VM started.'
  exit 0
fi
cd "$provider"
payload=$(cat <<'POWERSHELL'
#Requires -Version 5.1
<#
.SYNOPSIS
    Collect configuration evidence for NemesIIS and IIS2Bleed research.
.DESCRIPTION
    Read-only by default. Run locally on Windows Server or via WinRM.
    GOAD/Vagrant/Ansible remain responsible for hostname, DNS and domain join.
    Does not change firewall rules, update policy or security patch levels.
.EXAMPLE
    .\Setup-NemesIIS-IIS2Bleed.ps1
.EXAMPLE
    .\Setup-NemesIIS-IIS2Bleed.ps1 -InstallIIS
.EXAMPLE
    .\Setup-NemesIIS-IIS2Bleed.ps1 -DryRun
    Preview missing IIS features and collect baseline without installing.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param([switch]$InstallIIS, [switch]$DryRun)
$ErrorActionPreference = 'Stop'
$features = @('Web-Server','Web-Asp-Net45','Web-Net-Ext45','Web-Mgmt-Tools','Web-Mgmt-Console','Web-Scripting-Tools')
Import-Module ServerManager
if ($DryRun -or ($InstallIIS -and $WhatIfPreference)) {
    Write-Output "`n=== DRY RUN: IIS feature installation plan ==="
    Get-WindowsFeature -Name $features | Select-Object Name, InstallState, @{Name='PlannedAction';Expression={switch ([string]$_.InstallState) { 'Installed' {'Skip - already installed'} 'InstallPending' {'Pending - restart may be required'} 'Available' {'Would install'} 'Removed' {'Would install - source may be required'} default {'Review state'} }}} | Format-Table -AutoSize
    Write-Output 'No features will be installed. Additional dependencies may be selected by Windows during installation.'
}
if ($InstallIIS -and -not $DryRun -and $PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Install requested IIS and ASP.NET features')) {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run as Administrator to install Windows features.'
    }
    $result = Install-WindowsFeature -Name $features -IncludeManagementTools
    $result | Format-List Success, RestartNeeded, ExitCode, FeatureResult
    if (-not $result.Success) { throw 'IIS feature installation failed.' }
    if ($result.RestartNeeded -eq 'Yes') { Write-Warning 'Restart required; rerun this script after restarting.' }
}
$script:baselineFailures = 0
function Emit-Status($state,$label,$detail) { Write-Output "GOAD_STATUS|$state|$label|$detail" }

Write-Output "`n=== Operating system and domain ==="
try {
$os = Get-CimInstance Win32_OperatingSystem
$computer = Get-CimInstance Win32_ComputerSystem
$build = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
[pscustomobject]@{
    Hostname = $computer.Name
    Domain = $computer.Domain
    DomainJoined = $computer.PartOfDomain
    OperatingSystem = $os.Caption
    Build = "$($build.CurrentBuild).$($build.UBR)"
} | Format-List
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== Network configuration ==="
try {
ipconfig /all
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== Installed hotfixes (not exhaustive) ==="
try {
Get-CimInstance Win32_QuickFixEngineering | Sort-Object HotFixID | Format-Table HotFixID, Description, InstalledOn -AutoSize
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== NemesIIS: .NET Framework ==="
try {
$net = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue
if ($net) { $net | Select-Object Version, Release | Format-List } else { Write-Warning '.NET Framework v4 Full registry key not found.' }
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== NemesIIS: System.Web.dll ==="
try {
foreach ($architecture in @('Framework64','Framework')) {
    $dll = Join-Path $env:windir "Microsoft.NET\$architecture\v4.0.30319\System.Web.dll"
    if (Test-Path $dll) {
        $item = Get-Item $dll
        [pscustomobject]@{ Path = $dll; ProductVersion = $item.VersionInfo.ProductVersion; FileVersion = $item.VersionInfo.FileVersion } | Format-List
    }
}
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== IIS features ==="
try {
Get-WindowsFeature -Name $features | Format-Table DisplayName, Name, InstallState -AutoSize
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== IIS version and service ==="
try {
$iis = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\InetStp' -ErrorAction SilentlyContinue
if ($iis) { $iis | Select-Object VersionString, MajorVersion, MinorVersion | Format-List }
Get-Service W3SVC -ErrorAction SilentlyContinue | Format-Table Name, Status
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== Local HTTP check ==="
try {
try {
    $response = Invoke-WebRequest -Uri 'http://127.0.0.1/' -Method Head -UseBasicParsing -TimeoutSec 10
    [pscustomobject]@{ StatusCode = $response.StatusCode; Server = $response.Headers['Server']; PoweredBy = $response.Headers['X-Powered-By'] } | Format-List
} catch { Write-Warning "HTTP check failed: $($_.Exception.Message)" }
Write-Output 'Inventory complete. Software versions alone do not establish CVE exploitability.'
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== IIS2Bleed: HTTP.sys driver ==="
try {
$driver = Get-Item (Join-Path $env:windir 'System32\drivers\http.sys')
$driver.VersionInfo | Select-Object FileVersion, ProductVersion | Format-List
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== IIS2Bleed: HTTP protocol configuration indicators ==="
try {
$http = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\HTTP\Parameters' -ErrorAction SilentlyContinue
foreach ($name in @('EnableHttp2Tls','EnableHttp2Cleartext','EnableHttp3')) {
    $property = if ($null -ne $http) { $http.PSObject.Properties[$name] } else { $null }
    $value = if ($null -eq $property) { 'Not explicitly configured' } else { $property.Value }
    [pscustomobject]@{ Setting = $name; Value = $value }
}
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "`n=== IIS website bindings ==="
try {
if (Get-Module -ListAvailable WebAdministration) {
    Import-Module WebAdministration
    Get-WebBinding | Select-Object protocol, bindingInformation, sslFlags | Format-Table -AutoSize
} else { Write-Warning 'WebAdministration module unavailable.' }
Write-Output 'Registry indicators and bindings do not prove negotiated HTTP protocol support or vulnerability.'
Write-Output 'Compare the collected evidence with Microsoft advisories for both reported vulnerabilities. No exploit requests are sent.'
} catch { $script:baselineFailures++; Write-Output "[WARNING] Check failed: $($_.Exception.Message)" }
Write-Output "[SUMMARY] Baseline section failures: $script:baselineFailures"
if ($computer -and $computer.PartOfDomain -and $computer.Domain -eq 'sevenkingdoms.local' -and $computer.Name -eq 'OLDTOWN') { Emit-Status PASS 'Hostname / domain' "$($computer.Name) / $($computer.Domain)" } else { Emit-Status WARN 'Hostname / domain' 'Expected membership not confirmed' }
try {
    $states = @(Get-WindowsFeature -Name $features)
    $count = @($states | Where-Object { $_.InstallState -eq 'Installed' }).Count
    $pending = @($states | Where-Object { $_.InstallState -eq 'InstallPending' }).Count
    $state = if ($count -eq $features.Count) { 'PASS' } else { 'WARN' }
    Emit-Status $state 'IIS / ASP.NET features' "$count/$($features.Count) installed; $pending pending"
    $svc = Get-Service W3SVC -ErrorAction Stop
    if ($svc.Status -eq 'Running') { Emit-Status PASS 'IIS service' 'Running' } else { Emit-Status WARN 'IIS service' ([string]$svc.Status) }
} catch { Emit-Status WARN 'IIS verification' 'Could not verify feature or service state' }
if ($response -and $response.StatusCode -eq 200) { Emit-Status PASS 'Local HTTP' '200 OK' } else { Emit-Status WARN 'Local HTTP' 'HTTP 200 not confirmed' }
if ($net -and $net.Release) { Emit-Status INFO '.NET Framework' "$($net.Version) / release $($net.Release)" } else { Emit-Status WARN '.NET Framework' 'Not confirmed' }
if ($driver) { Emit-Status INFO 'HTTP.sys version' $driver.VersionInfo.FileVersion }
if ($script:baselineFailures -eq 0) { Emit-Status PASS 'Baseline exceptions' '0 caught exceptions' } else { Emit-Status WARN 'Baseline exceptions' "$script:baselineFailures caught exceptions" }
# Published patch references (2026-12-09): nemesiis.org fixed builds;
# kudelskisecurity.com/research/iis2bleed; MSRC CVE advisories.
Write-Output "`n=== CVE patch and exposure assessment ==="
$restart = $null
try {
    $restart = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or ($pending -gt 0)
    if ($restart) { Emit-Status WARN 'Restart indicators' 'Restart pending' } else { Emit-Status PASS 'Restart indicators' 'No checked indicators present' }
} catch { Emit-Status WARN 'Restart indicators' 'Unknown' }
try {
    $fixed = $null
    if ($net.Release -ge 533320 -and $build.CurrentBuild -in @('20348','26100')) { $fixed = [version]'4.8.9366.0' }
    elseif ($net.Release -ge 528040 -and $net.Release -lt 533320 -and $build.CurrentBuild -in @('14393','17763','20348')) { $fixed = [version]'4.8.4813.0' }
    $versions = @()
    foreach ($arch in @('Framework','Framework64')) {
        $file = Join-Path $env:windir "Microsoft.NET\$arch\v4.0.30319\System.Web.dll"
        if (Test-Path $file) { $versions += [version]((Get-Item $file).VersionInfo.ProductVersion -replace ' .*','') }
    }
    if ($fixed -and $versions.Count -eq 2) {
        Write-Output "NemesIIS: installed v4 DLLs $($versions -join ', '); configured threshold $fixed (not independently verified)"
        if (@($versions | Where-Object { $_ -lt $fixed }).Count) { Emit-Status WARN 'NemesIIS CVE-2026-142748' 'Below configured, unverified DLL threshold; exposure not proven' }
        elseif ($restart -eq $false) { Emit-Status INFO 'NemesIIS CVE-2026-142748' 'Checked v4 DLLs meet fixed version; runtime/GAC not verified' }
        else { Emit-Status WARN 'NemesIIS CVE-2026-142748' 'Fixed v4 DLLs on disk; restart state requires review' }
    } else { Emit-Status WARN 'NemesIIS CVE-2026-142748' 'Inconclusive: unsupported branch or missing evidence' }
} catch { Emit-Status WARN 'NemesIIS CVE-2026-142748' 'Inconclusive: version check failed' }
try {
    $minimum = @{ '20348'=6016; '17763'=9623; '26100'=34029 }
    $branch = [string]$build.CurrentBuild
    if ($minimum.ContainsKey($branch) -and $null -ne $build.UBR) {
        Write-Output "IIS2Bleed: OS build $branch.$($build.UBR); configured cumulative update threshold $branch.$($minimum[$branch]) (not independently verified)"
        if ([int]$build.UBR -lt $minimum[$branch]) { Emit-Status WARN 'IIS2Bleed CVE-2026-145705' 'Below configured, unverified OS threshold; exposure not proven' }
        elseif ($restart -eq $false) { Emit-Status INFO 'IIS2Bleed CVE-2026-145705' 'OS build meets standard fix threshold; loaded driver not verified' }
        else { Emit-Status WARN 'IIS2Bleed CVE-2026-145705' 'OS build meets threshold; restart state requires review' }
    } else { Emit-Status WARN 'IIS2Bleed CVE-2026-145705' 'Inconclusive: unsupported OS build' }
} catch { Emit-Status WARN 'IIS2Bleed CVE-2026-145705' 'Inconclusive: build check failed' }
Emit-Status INFO 'ASP.NET runtime' 'Feature inventory only; application execution not verified'
Emit-Status INFO 'HTTP/2 and HTTP/3' 'Host negotiation checks follow if curl supports them'
Emit-Status INFO 'Active CVE confirmation' 'Not performed; patch evidence only' 

POWERSHELL
)

argument=''
case "$mode" in --install) argument='-InstallIIS';; --dry-run) argument='-DryRun';; esac
printf '[POWERSHELL] Invocation argument: %s\n' "${argument:-none}"
encoded=$(printf '& {\n%s\n} %s\n' "$payload" "$argument" | iconv -f UTF-8 -t UTF-16LE | base64 -w0)
echo '[EXECUTE] Embedded PowerShell via Vagrant WinRM '
# Preserve full output and capture machine-readable summary rows.
log=$(mktemp)
if vagrant winrm GOAD-SRV04 -c "powershell.exe -NoProfile -EncodedCommand $encoded" | tee "$log"; then
  record PASS "WinRM execution" "Completed"
else
  record FAIL "WinRM execution" "Command failed"
  rm -f "$log"
  exit 1
fi
while IFS='|' read -r marker status label detail; do
  [[ $marker == GOAD_STATUS ]] || continue
  record "$status" "$label" "${detail%$'\r'}"
done < "$log"
if ! grep -q '^GOAD_STATUS|' "$log"; then record WARN "Guest summary" "No structured results received"; fi
rm -f "$log"
if [[ $mode != --dry-run ]]; then
  if command -v curl >/dev/null; then
    curl_features=$(curl --version)
    for protocol in 2 3; do
      flag=--http2; expected=2; feature=HTTP2
      if [[ $protocol == 3 ]]; then flag=--http3-only; expected=3; feature=HTTP3; fi
      if ! grep -Eq "(^|[[:space:]])$feature([[:space:]]|$)" <<< "$curl_features"; then
        record INFO "HTTP/$protocol negotiation" "Local curl lacks $feature support"; continue
      fi
      if negotiated=$(curl "$flag" --insecure --noproxy '*' --head --silent --show-error --connect-timeout 5 --max-time 10 --output /dev/null --write-out '%{http_version}' https://192.168.56.25/); then
        if [[ $negotiated == "$expected" ]]; then record PASS "HTTP/$protocol negotiation" "Negotiated HTTP/$negotiated"; else record WARN "HTTP/$protocol negotiation" "Negotiated HTTP/$negotiated instead"; fi
      else
        record WARN "HTTP/$protocol negotiation" "HTTPS/QUIC unavailable or negotiation failed"
      fi
    done
  else
    record INFO "HTTP protocol negotiation" "curl unavailable"
  fi
fi
final_status=$(vagrant status GOAD-SRV04 --machine-readable)
final_state=$(printf '%s\n' "$final_status" | awk -F, '$2=="GOAD-SRV04" && $3=="state" {s=$4} END {print s}')
if [[ $final_state == running ]]; then
  record PASS "Final VM state" "$backend / running"
else
  record WARN "Final VM state" "$backend / ${final_state:-unknown}"
fi
echo "[COMPLETE] $mode (review baseline warnings above)"
