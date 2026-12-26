# Telco Cloud 5G lab: a k3s cluster in Docker, created by k3d
# Owner: Person 3 (Infra). Calico variant: Person 2 (Network & Security).
#
# Usage (PowerShell, from the repo root, Docker Desktop running):
#   .\infra\k3d\lab.ps1 start                -> load SCTP/TUN, create (or restart) the cluster, CNI flannel
#   .\infra\k3d\lab.ps1 start -Cni calico    -> same with Calico (the CNI is chosen at creation only)
#   .\infra\k3d\lab.ps1 start -Agents 0      -> a single node, to save RAM
#   .\infra\k3d\lab.ps1 stop                 -> stop the cluster (everything is kept)
#   .\infra\k3d\lab.ps1 delete               -> delete the cluster (Argo CD rebuilds everything)
#   .\infra\k3d\lab.ps1 status
#   .\infra\k3d\lab.ps1 images               -> only pull the two k3d helper images (from ghcr.io)
#
# Filtered networks: the Calico manifests are read from the repo (network/calico/upstream), so
# nothing is downloaded from GitHub. If a network blocks ghcr.io, run "lab.ps1 images" once on
# another network (phone hotspot): Docker keeps the two k3d helper images.
#
# This file is kept ASCII-only on purpose (Windows PowerShell 5.1 reads files without BOM as ANSI).

param(
    [Parameter(Position = 0)]
    [ValidateSet("start", "stop", "delete", "status", "images")]
    [string]$Action = "status",
    [ValidateSet("flannel", "calico")]
    [string]$Cni = "flannel",
    [int]$Agents = -1,
    [string]$WslDistro = "Ubuntu",
    [string]$CalicoVersion = "v3.33.1"
)

$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = (Resolve-Path (Join-Path $here "..\..")).Path
$cluster = "telco"

function Invoke-Native {
    param([string]$Exe, [string[]]$Arguments)
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Exe $($Arguments -join ' ') failed (exit code $LASTEXITCODE)"
    }
}

function Assert-Tool {
    param([string]$Name, [string]$Install)
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "$Name is not installed. Install it with: $Install"
    }
}

function Assert-Docker {
    Assert-Tool "docker" "winget install -e --id Docker.DockerDesktop"
    # Never redirect the stderr of a native command here: Windows PowerShell 5.1 would turn
    # it into an exception ($ErrorActionPreference = "Stop"). Docker errors simply show up.
    $null = & docker info --format "{{.ServerVersion}}"
    if ($LASTEXITCODE -ne 0) {
        throw "Docker Desktop is not running: start it, wait for 'Engine running', then retry."
    }
}

function Enable-KernelModules {
    # SCTP (5G interface N2) and TUN (UPF and UE tunnels) are modules of the WSL2 kernel.
    # That kernel is shared by every WSL distro and by Docker Desktop: load them after each restart.
    foreach ($module in @("sctp", "tun")) {
        & wsl.exe -d $WslDistro -u root modprobe $module
        if ($LASTEXITCODE -ne 0) {
            throw "modprobe $module failed in the WSL distro '$WslDistro'. Install it with: wsl --install -d Ubuntu (or pass -WslDistro <name>, see: wsl -l -v)"
        }
    }
    Write-Host "==> Kernel modules sctp and tun loaded in the WSL2 kernel"
}

function Install-K3dHelperImages {
    # Next to the nodes, k3d runs a load balancer (k3d-proxy) and a tools container (k3d-tools).
    # Their images come from ghcr.io, tagged with the k3d version: "k3d version v5.9.0" -> 5.9.0.
    # Some networks block the servers behind ghcr.io: one pull on another network is enough,
    # because Docker keeps the images (only "docker image prune -a" removes them).
    $text = (& k3d version) -join "`n"
    if ($text -match "k3d version v([0-9][^\s]*)") {
        $tag = $Matches[1]
    }
    else {
        throw "Could not read the k3d version (command: k3d version)."
    }
    foreach ($name in @("k3d-proxy", "k3d-tools")) {
        $image = "ghcr.io/k3d-io/${name}:$tag"
        if (& docker image ls -q $image) { continue }
        Write-Host "==> Pulling $image"
        & docker pull $image
        if ($LASTEXITCODE -ne 0) {
            throw ("Could not pull $image. If this network blocks ghcr.io, switch once to another " +
                "network (phone hotspot), run: .\infra\k3d\lab.ps1 images, then switch back. " +
                "See infra/README.md, troubleshooting.")
        }
    }
    Write-Host "==> k3d helper images ready in Docker (k3d $tag)"
}

function Get-CalicoManifest {
    param([string]$File)
    # The Calico manifests are kept in the repo (exact copy of projectcalico/calico, see the
    # README there): nothing is downloaded, so this also works when raw.githubusercontent.com is blocked.
    $path = Join-Path $repo "network\calico\upstream\$CalicoVersion\$File"
    if (-not (Test-Path $path)) {
        throw "Calico $CalicoVersion is not in the repo ($path). Add it with network/calico/upstream/update.sh (see network/calico/upstream/README.md)."
    }
    return $path
}

function Test-ClusterExists {
    $json = (& k3d cluster list -o json) -join "`n"
    if (-not $json) { return $false }
    $clusters = $json | ConvertFrom-Json
    return [bool]($clusters | Where-Object { $_.name -eq $cluster })
}

function Install-Calico {
    $version = ((& kubectl version -o json) -join "`n") | ConvertFrom-Json
    $minor = [int]($version.serverVersion.minor -replace "[^0-9]", "")
    # Kubernetes 1.36+: MutatingAdmissionPolicy v1. On 1.34/1.35 Calico ships a v1beta1 variant,
    # and cluster-calico.yaml turns that beta API on (it is off by default).
    $crdFile = "v3_projectcalico_org-v1beta1.yaml"
    if ($minor -ge 36) { $crdFile = "v3_projectcalico_org.yaml" }
    Write-Host "==> Calico $CalicoVersion on Kubernetes 1.$minor (manifests from network/calico/upstream)"
    Invoke-Native kubectl @("apply", "--server-side", "--force-conflicts", "-f", (Get-CalicoManifest $crdFile))
    Invoke-Native kubectl @("apply", "--server-side", "--force-conflicts", "-f", (Get-CalicoManifest "tigera-operator.yaml"))
    Invoke-Native kubectl @("-n", "tigera-operator", "rollout", "status", "deploy/tigera-operator", "--timeout=300s")
    $resources = Join-Path $repo "network\calico\custom-resources.yaml"
    for ($try = 1; $try -le 12; $try++) {
        & kubectl apply -f $resources
        if ($LASTEXITCODE -eq 0) { return }
        Write-Host "    operator not ready yet, new try in 10 s ($try/12)"
        Start-Sleep -Seconds 10
    }
    throw "Could not apply $resources"
}

switch ($Action) {
    "start" {
        Assert-Docker
        Assert-Tool "k3d" "winget install -e --id k3d.k3d"
        Assert-Tool "kubectl" "winget install -e --id Kubernetes.kubectl"
        Enable-KernelModules
        Install-K3dHelperImages
        if (Test-ClusterExists) {
            if ($PSBoundParameters.ContainsKey("Cni")) {
                Write-Warning "The CNI is chosen when the cluster is created. To change it: lab.ps1 delete, then start again."
            }
            Write-Host "==> Starting the existing cluster k3d-$cluster"
            Invoke-Native k3d @("cluster", "start", $cluster)
            Invoke-Native kubectl @("config", "use-context", "k3d-$cluster")
        }
        else {
            $config = "cluster.yaml"
            if ($Cni -eq "calico") {
                $config = "cluster-calico.yaml"
                $null = Get-CalicoManifest "tigera-operator.yaml"   # stop now if this version is missing
            }
            $createArgs = @("cluster", "create", "--config", (Join-Path $here $config))
            if ($Agents -ge 0) { $createArgs += @("--agents", "$Agents") }
            Write-Host "==> Creating the cluster k3d-$cluster (CNI: $Cni)"
            Invoke-Native k3d $createArgs
            if ($Cni -eq "calico") { Install-Calico }
        }
        Write-Host "==> Waiting for the nodes (first start: a few minutes)"
        Invoke-Native kubectl @("wait", "--for=condition=Ready", "nodes", "--all", "--timeout=600s")
        & kubectl get nodes -o wide
        Write-Host ""
        Write-Host "Lab ready (kubectl context: k3d-$cluster). Next step: the guide of your role."
    }
    "images" {
        Assert-Docker
        Assert-Tool "k3d" "winget install -e --id k3d.k3d"
        Install-K3dHelperImages
    }
    "stop" { Invoke-Native k3d @("cluster", "stop", $cluster) }
    "delete" { Invoke-Native k3d @("cluster", "delete", $cluster) }
    "status" {
        & k3d cluster list
        & kubectl get nodes -o wide
    }
}
