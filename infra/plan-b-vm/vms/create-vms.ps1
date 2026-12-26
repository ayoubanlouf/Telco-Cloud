# Create the k3s VMs with Multipass (Windows PowerShell)
# Owner: Person 3 - Infra
#
# Usage:
#   .\create-vms.ps1                       -> personal VM: 4 GB RAM, 2 CPU, 20 GB disk (the team's plan, PC with 8 GB RAM)
#   .\create-vms.ps1 -Light                -> 5 GB RAM, 2 CPU, 30 GB disk (whole project on a PC with 8 GB RAM)
#   .\create-vms.ps1 -ServerMemory 10G -ServerCpus 4 -ServerDisk 40G              (PC with 16 GB RAM)
#   .\create-vms.ps1 -ServerMemory 10G -ServerCpus 4 -ServerDisk 40G -Agents 2    -> 3 VMs (PC with 32 GB RAM)
#
# If PowerShell refuses to run scripts:
#   powershell -ExecutionPolicy Bypass -File .\create-vms.ps1
#
# Driver: keep the default one (hcs since Multipass 1.17). It works on every Windows edition;
# the Hyper-V and VirtualBox drivers are deprecated.
#
# Safety: the script refuses to create VMs that would leave less than 2.5 GB of RAM
# to Windows (use -Force to bypass).
#
# Note: this file is kept ASCII-only on purpose (Windows PowerShell 5.1 reads
# files without BOM as ANSI, accents would be garbled).

param(
    [switch]$Light,
    [switch]$Force,
    [int]$Agents = 0,
    [int]$ServerCpus = 2,
    [string]$ServerMemory = "4G",
    [string]$ServerDisk = "20G",
    [int]$AgentCpus = 2,
    [string]$AgentMemory = "6G",
    [string]$AgentDisk = "30G",
    [string]$Image = "24.04",
    [int]$TimeoutSeconds = 1800
)

$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$cloudInit = Join-Path $here "cloud-init.yaml"

if ($Light) {
    if (-not $PSBoundParameters.ContainsKey("ServerMemory")) { $ServerMemory = "5G" }
    if (-not $PSBoundParameters.ContainsKey("ServerDisk")) { $ServerDisk = "30G" }
}

function Invoke-Multipass {
    param([string[]]$Arguments)
    & multipass @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "multipass $($Arguments -join ' ') failed (exit code $LASTEXITCODE)"
    }
}

function New-Vm {
    param([string]$Name, [int]$Cpus, [string]$Memory, [string]$Disk)
    # At first boot, cloud-init installs Ansible: this can take longer than Multipass's default 5 minutes
    & multipass launch $Image --name $Name --cpus $Cpus --memory $Memory --disk $Disk `
        --timeout $TimeoutSeconds --cloud-init $cloudInit
    if ($LASTEXITCODE -eq 75) {
        throw ("Timed out, but the VM may still be getting ready. Wait for it with: " +
            "multipass exec $Name -- cloud-init status --wait")
    }
    if ($LASTEXITCODE -ne 0) {
        throw "multipass launch failed for $Name (exit code $LASTEXITCODE)"
    }
}

function ConvertTo-GB {
    param([string]$Size)
    $number = [double]($Size -replace "[^0-9.]", "")
    if ($Size -match "[Mm]") { return $number / 1024 }
    return $number
}

if (-not (Get-Command multipass -ErrorAction SilentlyContinue)) {
    throw "Multipass is not installed: https://canonical.com/multipass/install (then open a new PowerShell window)"
}

# --- RAM check: Windows itself needs about 2.5 to 3 GB ---
$hostGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
$freeGB = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1)
$vmGB = (ConvertTo-GB $ServerMemory) + $Agents * (ConvertTo-GB $AgentMemory)
Write-Host "==> This PC has $hostGB GB of RAM ($freeGB GB free now); VMs requested: $vmGB GB"
if ((($hostGB - $vmGB) -lt 2.5) -and (-not $Force)) {
    throw ("Not enough RAM would be left for Windows. On an 8 GB PC, use '.\create-vms.ps1' " +
        "without any option (4 GB VM). Add -Force to bypass this check.")
}
if ($freeGB -lt $vmGB) {
    Write-Warning "Only $freeGB GB of RAM is free and the VM needs $vmGB GB: close your other applications (browser, Docker Desktop)."
}

Write-Host "==> Creating VM k3s-server ($ServerCpus CPU, $ServerMemory RAM, $ServerDisk disk): 5 to 15 minutes"
New-Vm "k3s-server" $ServerCpus $ServerMemory $ServerDisk

for ($i = 1; $i -le $Agents; $i++) {
    Write-Host "==> Creating VM k3s-agent-$i ($AgentCpus CPU, $AgentMemory RAM)"
    New-Vm "k3s-agent-$i" $AgentCpus $AgentMemory $AgentDisk
}

if ($Agents -gt 0) {
    Write-Host "==> SSH key so that Ansible (on k3s-server) can reach the agents"
    Invoke-Multipass @("exec", "k3s-server", "--", "bash", "-c",
        "test -f /home/ubuntu/.ssh/id_ed25519 || ssh-keygen -t ed25519 -N '' -q -f /home/ubuntu/.ssh/id_ed25519")
    $pub = (& multipass exec k3s-server -- cat /home/ubuntu/.ssh/id_ed25519.pub | Out-String).Trim()
    for ($i = 1; $i -le $Agents; $i++) {
        Invoke-Multipass @("exec", "k3s-agent-$i", "--", "bash", "-c",
            "echo '$pub' >> /home/ubuntu/.ssh/authorized_keys")
    }
}

Write-Host ""
Write-Host "==> VM ready:"
Invoke-Multipass @("list")
Write-Host ""
Write-Host "Next steps: infra/plan-b-vm/README.md (send the project to the VM, then run Ansible)"
