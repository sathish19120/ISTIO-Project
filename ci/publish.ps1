. "$PSScriptRoot/common.ps1"

$image = Read-Json 'reports/image.json'
$auth = Join-Path ([IO.Path]::GetTempPath()) ("meshshop-auth-" + [guid]::NewGuid())
New-Item -ItemType Directory $auth | Out-Null

try {
    $env:MESHSHOP_DOCKER_CONFIG = $auth

@'
import os
import pathlib
import re
import subprocess

token = pathlib.Path(os.environ["PAT_FILE"]).read_text(
    encoding="utf-8-sig"
).strip()

if not re.fullmatch(r"dckr_pat_[A-Za-z0-9_-]+", token):
    raise SystemExit("Invalid Docker Hub PAT file.")

result = subprocess.run(
    [
        "docker",
        "--config", os.environ["MESHSHOP_DOCKER_CONFIG"],
        "login", "docker.io",
        "--username", "sathishsiddamsetty",
        "--password-stdin",
    ],
    input=token.encode("ascii"),
)

raise SystemExit(result.returncode)
'@ | python -

    if ($LASTEXITCODE -ne 0) {
        throw 'Docker Hub login failed.'
    }

    Run docker @('--config', $auth, 'push', $image.tag)
    Run docker @('--config', $auth, 'pull', $image.tag)

        $digests = & docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' $image.tag

    if ($LASTEXITCODE -ne 0) {
        throw 'Could not inspect the pushed image.'
    }

    $repo = $env:IMAGE_REPO -replace '^docker.io/', ''
    $pattern = '^(docker.io/)?' + [regex]::Escape($repo) + '@sha256:[a-f0-9]{64}$'

    $digest = $digests |
        ForEach-Object { ([string]$_).Trim() } |
        Where-Object { $_ -match $pattern } |
        Select-Object -First 1

    if (!$digest) {
        throw 'No matching registry digest was found.'
    }

    $digest = [string]$digest

    Save-Json (Join-Path (Get-Location).Path 'reports/release-image.json') @{
        image    = $digest
        revision = $image.revision
        tag      = $image.tag
    }
}
finally {
    Remove-Item -Recurse -Force $auth -ErrorAction SilentlyContinue
    Remove-Item Env:MESHSHOP_DOCKER_CONFIG -ErrorAction SilentlyContinue
}
