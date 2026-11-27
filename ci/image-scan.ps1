. "$PSScriptRoot/common.ps1"
$reports = Join-Path (Get-Location).Path 'reports'
$mounts = @('--mount',"type=bind,source=$reports,target=/out",'--mount','type=volume,source=meshshop-trivy-cache,target=/root/.cache/')
Run docker (@('run','--rm') + $mounts + @('aquasec/trivy:0.76.1','image','--input','/out/image.tar','--scanners','vuln','--severity','HIGH,CRITICAL','--exit-code','1','--format','json','--output','/out/image-vulnerabilities.json'))
Run docker (@('run','--rm') + $mounts + @('aquasec/trivy:0.76.1','image','--input','/out/image.tar','--format','cyclonedx','--output','/out/sbom.cdx.json'))
