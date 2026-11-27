. "$PSScriptRoot/common.ps1"
if ($env:GIT_COMMIT -notmatch '^[a-fA-F0-9]{40,64}$') { throw 'Checkout must provide GIT_COMMIT.' }
$tag = "$($env:IMAGE_REPO):$($env:GIT_COMMIT.Substring(0,12))-$env:BUILD_NUMBER"
Run docker @('build','--pull','--build-arg',"PYTHON_BASE=$env:PYTHON_BASE",'--tag',$tag,'.')
Save-Json (Join-Path (Get-Location).Path 'reports/image.json') @{ tag=$tag; revision=$env:GIT_COMMIT }
# Scan an exported image without mounting Docker's privileged API socket into a scanner.
Run docker @('save','--output','reports/image.tar',$tag)
