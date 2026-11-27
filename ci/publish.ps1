. "$PSScriptRoot/common.ps1"
$image = Read-Json 'reports/image.json'
$auth = Join-Path ([IO.Path]::GetTempPath()) ("meshshop-auth-" + [guid]::NewGuid())
New-Item -ItemType Directory $auth | Out-Null
try {
    $env:REG_PASS | & docker --config $auth login docker.io --username $env:REG_USER --password-stdin
    if ($LASTEXITCODE -ne 0) { throw 'Docker Hub login failed.' }
    Run docker @('--config',$auth,'push',$image.tag)
    # Pull the just-pushed tag to populate its registry digest consistently.
    Run docker @('--config',$auth,'pull',$image.tag)
    $digests = & docker image inspect --format '{{json .RepoDigests}}' $image.tag
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect the pushed image.' }
    $entries = @($digests | ConvertFrom-Json)
    $repo = $env:IMAGE_REPO -replace '^docker.io/',''
    $digest = $entries | Where-Object { $_ -match ('^(docker.io/)?' + [regex]::Escape($repo) + '@sha256:[a-f0-9]{64}$') } | Select-Object -First 1
    if (!$digest) { throw 'No matching registry digest was found.' }
    Save-Json (Join-Path (Get-Location).Path 'reports/release-image.json') @{ image=$digest; revision=$image.revision; tag=$image.tag }
}
finally {
    Remove-Item -Recurse -Force $auth -ErrorAction SilentlyContinue
}
