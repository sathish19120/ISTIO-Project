. "$PSScriptRoot/common.ps1"
foreach ($name in @('git','python','docker','terraform','kubectl','istioctl')) {
    if (!(Get-Command $name -ErrorAction SilentlyContinue)) { throw "Install $name on the Windows agent and restart the agent." }
}
if ($env:IMAGE_REPO -match 'YOUR_' -or $env:IMAGE_REPO -notmatch '^docker\.io/[a-z0-9][a-z0-9_-]*/[a-z0-9][a-z0-9._-]*$') {
    throw 'Set IMAGE_REPO to docker.io/YOUR_ACTUAL_DOCKERHUB_USER/mesh-shop (public repository).'
}
if (!(Split-Path -IsAbsolute $env:STATE_ROOT)) { throw 'STATE_ROOT must be an absolute persistent Windows path.' }
Run docker @('info','--format','{{.OSType}}')
$kind = & docker info --format '{{.OSType}}'
if ($LASTEXITCODE -ne 0 -or $kind.Trim() -ne 'linux') { throw 'Docker Desktop must be running Linux containers.' }
Run terraform @('version')
Run kubectl @('version','--client')
Run istioctl @('version','--remote=false')

if ($env:CANARY_HOLD_SECONDS -notmatch '^([0-9]|[1-9][0-9]|1[01][0-9]|120)$') { throw 'CANARY_HOLD_SECONDS must be from 0 to 120.' }
