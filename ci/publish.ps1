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
