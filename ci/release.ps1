. "$PSScriptRoot/common.ps1"
$namespace = 'meshshop-cicd'
$tf = Join-Path (Get-Location).Path 'devsecops/terraform'
$stateRoot = [IO.Path]::GetFullPath($env:STATE_ROOT)
$workspaceRoot = [IO.Path]::GetFullPath((Get-Location).Path).TrimEnd('\') + '\'
if ($stateRoot.StartsWith($workspaceRoot,[StringComparison]::OrdinalIgnoreCase)) { throw 'Keep STATE_ROOT outside the disposable Jenkins workspace.' }
New-Item -ItemType Directory -Force $stateRoot | Out-Null
# Windows process-held lock also protects this state from another job using the kit.
$lock = [IO.File]::Open((Join-Path $stateRoot 'release.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
$receipt = Join-Path $stateRoot 'release.json'
$plan = Join-Path $stateRoot 'release.tfplan'
$vars = Join-Path $tf 'release.auto.tfvars.json'
$events = [Collections.Generic.List[object]]::new()
$release = Read-Json 'reports/release-image.json'
$stable = $null
$mutated = $false
function Event([string]$Name,[string]$Status) {
    Write-Host "RELEASE PHASE: $Name - $Status"
    $events.Add(@{phase=$Name;status=$Status;time=[DateTime]::UtcNow.ToString('o')})
}
function Apply-Terraform([string]$StableImage,[string]$StableRevision,[string]$CandidateImage,[string]$CandidateRevision,[string]$Mode) {
    Save-Json $vars @{
        kubeconfig_path=$env:KUBECONFIG; kube_context=$env:KUBE_CONTEXT
        namespace=$namespace; stable_image=$StableImage; stable_revision=$StableRevision
        candidate_image=$CandidateImage; candidate_revision=$CandidateRevision
        candidate_failure_mode=$Mode
    }
    Run terraform @("-chdir=$tf",'plan','-input=false',"-out=$plan")
    Run terraform @("-chdir=$tf",'apply','-input=false',$plan)
    foreach ($deployment in @('storefront','payment-v1','payment-v2','probe')) {
        Run kubectl @('--context',$env:KUBE_CONTEXT,'rollout','status',"deployment/$deployment",'-n',$namespace,'--timeout=180s')
    }
    $podText = & kubectl --context $env:KUBE_CONTEXT get pods -n $namespace -o json
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect injected Pods.' }
    foreach ($pod in ($podText | ConvertFrom-Json).items) {
        if ($pod.metadata.deletionTimestamp) { continue }
        $containers = @($pod.spec.containers) + @($pod.spec.initContainers)
        if (!($containers | Where-Object {$_.name -eq 'istio-proxy'})) { throw "Missing sidecar in $($pod.metadata.name)." }
    }
}
function Set-Traffic([int]$V2) {
    $hostName = "payment.$namespace.svc.cluster.local"
    $route = @{
        apiVersion='networking.istio.io/v1';kind='VirtualService'
        metadata=@{name='payment-release';namespace=$namespace}
        spec=@{hosts=@($hostName);http=@(
            @{match=@(@{headers=@{'x-canary'=@{exact='yes'}}});retries=@{attempts=0};route=@(@{destination=@{host=$hostName;subset='v2'}})},
            @{retries=@{attempts=0};timeout='5s';route=@(
                @{destination=@{host=$hostName;subset='v1'};weight=(100-$V2)},
                @{destination=@{host=$hostName;subset='v2'};weight=$V2}
            )}
        )}
    }
    $json = ConvertTo-Json -InputObject $route -Depth 25
    $json | & kubectl --context $env:KUBE_CONTEXT apply -f -
    if ($LASTEXITCODE -ne 0) { throw 'Could not apply traffic policy.' }
    Run istioctl @('--context',$env:KUBE_CONTEXT,'analyze','-n',$namespace)
    Start-Sleep -Seconds 3
}
function Gate([string]$Name,[string]$Version,[string]$Revision,[int]$Count,[bool]$Canary) {
    $arguments = @('--context',$env:KUBE_CONTEXT,'exec','-i','deployment/probe','-n',$namespace,'-c','app','--','python','-','--requests',"$Count",'--expect-version',$Version,'--max-p95-ms','1000','--max-error-rate','0')
    if ($Revision) { $arguments += @('--expect-revision',$Revision) }
    if ($Canary) { $arguments += '--canary' }
    $raw = Get-Content -Raw "$PSScriptRoot/probe.py" | & kubectl @arguments
    $exitCode = $LASTEXITCODE
    $outputPath = Join-Path (Join-Path (Get-Location).Path 'reports') "$Name.json"
    [IO.File]::WriteAllText($outputPath,($raw -join "`n"),[Text.UTF8Encoding]::new($false))
    if ($exitCode -ne 0) { throw "Release gate $Name failed. See reports/$Name.json." }
    $summary = $raw -join "`n" | ConvertFrom-Json
    if (!$summary.passed) { throw "Release gate $Name did not pass." }
    Event $Name 'PASS'
}
try {
    if (!(Test-Path $env:KUBECONFIG)) { throw 'Bind the kubeconfig Jenkins Secret file credential.' }
    # No API modifications until these checks pass.
    Run kubectl @('--context',$env:KUBE_CONTEXT,'get','nodes')
    Run kubectl @('--context',$env:KUBE_CONTEXT,'get','crd','virtualservices.networking.istio.io')
    Run istioctl @('--context',$env:KUBE_CONTEXT,'x','precheck')
    if (Test-Path $receipt) {
        $stable = Read-Json $receipt
        if ($stable.context -ne $env:KUBE_CONTEXT -or $stable.namespace -ne $namespace) { throw 'The persistent state belongs to another context or namespace.' }
    }
    elseif ($env:DEMO_FAILURE_MODE -ne 'none') { throw 'First bootstrap build must use failure mode none.' }
    Run terraform @("-chdir=$tf",'init','-input=false',"-backend-config=path=$($stateRoot.Replace('\','/'))/terraform.tfstate")
    Run terraform @("-chdir=$tf",'fmt','-check')
    Run terraform @("-chdir=$tf",'validate')
    if (!$stable) {
        Event 'bootstrap stable v1' 'START'
        $mutated = $true
        Apply-Terraform $release.image $release.revision $release.image $release.revision 'none'
        Set-Traffic 0
        Gate 'bootstrap-v1' 'v1' $release.revision 5 $false
        $stable = @{image=$release.image;revision=$release.revision;context=$env:KUBE_CONTEXT;namespace=$namespace}
        Save-Json $receipt $stable
    }
    # Keep known-good v1 serving while candidate Pods change.
    Set-Traffic 0
    Gate 'stable-before-release' 'v1' $stable.revision 5 $false
    $mutated = $true
    Event 'deploy candidate' 'START'
    Apply-Terraform $stable.image $stable.revision $release.image $release.revision $env:DEMO_FAILURE_MODE
    Gate 'candidate-smoke' 'v2' $release.revision 5 $true
    foreach ($weight in @(10,50,100)) {
        Event "canary $weight percent" 'START'
        Set-Traffic $weight
        Start-Sleep -Seconds ([int]$env:CANARY_HOLD_SECONDS)
        Gate "canary-$weight" 'any' '' 100 $false
    }
    # v2 serves traffic while v1 and Storefront are promoted to the scanned image.
    Event 'promote verified image to stable slot' 'START'
    Apply-Terraform $release.image $release.revision $release.image $release.revision 'none'
    Set-Traffic 0
    Gate 'promoted-stable-v1' 'v1' $release.revision 10 $false
    Save-Json $receipt @{image=$release.image;revision=$release.revision;context=$env:KUBE_CONTEXT;namespace=$namespace}
    Event 'release completed on stable v1' 'PASS'
}
catch {
    $reason = $_.Exception.Message
    Event 'release failed' $reason
    if ($mutated -and $stable) {
        try {
            Event 'rollback to verified image' 'START'
            # Move new calls toward the stable slot immediately, then restore both slots.
            Set-Traffic 0
            Apply-Terraform $stable.image $stable.revision $stable.image $stable.revision 'none'
            Set-Traffic 0
            Gate 'rollback-stable-v1' 'v1' $stable.revision 10 $false
            Event 'rollback verified' 'PASS'
        }
        catch { Event 'rollback needs operator recovery' $_.Exception.Message }
    }
    elseif ($mutated) { Event 'bootstrap recovery' 'No previously verified release exists. Inspect resources before retrying.' }
    throw $reason
}
finally {
    Save-Json (Join-Path (Join-Path (Get-Location).Path 'reports') 'release-stages.json') $events.ToArray()
    Remove-Item $vars -ErrorAction SilentlyContinue
    Remove-Item $plan -ErrorAction SilentlyContinue
    $lock.Dispose()
}
