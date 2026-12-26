# Create the k3s VMs with Multipass (Windows PowerShell)
# Owner: Person 3 - Infra
#
# Usage:
#   .\create-vms.ps1 -Light                          -> 1 VM, 5 GB RAM, 2 CPU  (PC with 8 GB RAM: whole project, light mode)
#   .\create-vms.ps1 -ServerMemory 4G -ServerCpus 2  -> personal VM for ONE part (5G core + RAN, or monitoring)
#   .\create-vms.ps1                                 -> 1 VM, 10 GB RAM, 4 CPU (PC with 16 GB RAM)
#   .\create-vms.ps1 -Agents 2                       -> 3 VMs (PC with 32 GB RAM)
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
    [int]$ServerCpus = 4,
    [string]$ServerMemory = "10G",
    [string]$ServerDisk = "40G",
    [int]$AgentCpus = 2,
    [string]$AgentMemory = "6G",
    [string]$AgentDisk = "30G",
    [string]$Image = "24.04"
)

$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$cloudInit = Join-Path $here "cloud-init.yaml"

if ($Light) {
    if (-not $PSBoundParameters.ContainsKey("ServerMemory")) { $ServerMemory = "5G" }
    if (-not $PSBoundParameters.ContainsKey("ServerCpus")) { $ServerCpus = 2 }
    if (-not $PSBoundParameters.ContainsKey("ServerDisk")) { $ServerDisk = "30G" }
}

function Invoke-Multipass {
    param([string[]]$Arguments)
    & multipass @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "multipass $($Arguments -join ' ') failed (exit code $LASTEXITCODE)"
    }
}

function ConvertTo-GB {
    param([string]$Size)
    $number = [double]($Size -replace "[^0-9.]", "")
    if ($Size -match "[Mm]") { return $number / 1024 }
    return $number
}

if (-not (Get-Command multipass -ErrorAction SilentlyContinue)) {
    throw "Multipass is not installed: https://multipass.run/install"
}

# --- RAM check: Windows itself needs about 2.5 to 3 GB ---
$hostGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
$vmGB = (ConvertTo-GB $ServerMemory) + $Agents * (ConvertTo-GB $AgentMemory)
Write-Host "==> This PC has $hostGB GB of RAM; VMs requested: $vmGB GB"
if ((($hostGB - $vmGB) -lt 2.5) -and (-not $Force)) {
    throw ("Not enough RAM would be left for Windows. On an 8 GB PC use " +
        "'.\create-vms.ps1 -Light' (whole project) or " +
        "'.\create-vms.ps1 -ServerMemory 4G -ServerCpus 2' (one part only). " +
        "Add -Force to bypass this check.")
}

Write-Host "==> Creating VM k3s-server ($ServerCpus CPU, $ServerMemory RAM, $ServerDisk disk)"
Invoke-Multipass @("launch", $Image, "--name", "k3s-server", "--cpus", "$ServerCpus",
    "--memory", $ServerMemory, "--disk", $ServerDisk, "--cloud-init", $cloudInit)

for ($i = 1; $i -le $Agents; $i++) {
    Write-Host "==> Creating VM k3s-agent-$i ($AgentCpus CPU, $AgentMemory RAM)"
    Invoke-Multipass @("launch", $Image, "--name", "k3s-agent-$i", "--cpus", "$AgentCpus",
        "--memory", $AgentMemory, "--disk", $AgentDisk, "--cloud-init", $cloudInit)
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
Write-Host "==> VMs ready. Note their IP addresses:"
Invoke-Multipass @("list")
Write-Host ""
Write-Host "Next step:  multipass shell k3s-server   (then follow infra/plan-b-vm/README.md)"
