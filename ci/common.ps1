$ErrorActionPreference = 'Stop'
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
function Run {
    param([string]$Program)
    [string[]]$nativeArguments = @($args | ForEach-Object { $_ })
    & $Program @nativeArguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed with exit code $LASTEXITCODE" }
}
function Save-Json {
    param([string]$Path, $Object)
    $json = ConvertTo-Json -InputObject $Object -Depth 30
    [IO.File]::WriteAllText($Path, $json, [Text.UTF8Encoding]::new($false))
}
function Read-Json([string]$Path) { Get-Content -Raw $Path | ConvertFrom-Json }
New-Item -ItemType Directory -Force reports | Out-Null
