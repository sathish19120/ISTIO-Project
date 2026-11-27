. "$PSScriptRoot/common.ps1"
$workspace = (Get-Location).Path
$reportPath = Join-Path $workspace 'reports'
$mounts = @('--mount',"type=bind,source=$workspace,target=/work,readonly",'--mount',"type=bind,source=$reportPath,target=/out")
$trivy = 'aquasec/trivy:0.76.1'
$semgrep = 'semgrep/semgrep:1.186.0'
# Each scanner must exit successfully. Finding errors and scanner errors block deployment.
& docker (@('run','--rm') + $mounts + @($semgrep,'semgrep','scan','--config','/work/security/semgrep.yml','--error','--metrics','off','--disable-version-check','--json','--output','/out/semgrep.raw.json','/work/src'))
$scanExit = $LASTEXITCODE
try { Run python @('ci/sanitize_source_reports.py','--kind','semgrep','--input','reports/semgrep.raw.json','--output','reports/semgrep.json') }
finally { Remove-Item reports/semgrep.raw.json -ErrorAction SilentlyContinue }
if ($scanExit -ne 0) { throw 'SAST failed or found a blocking issue.' }
& docker (@('run','--rm') + $mounts + @($trivy,'fs','--scanners','secret','--exit-code','1','--format','json','--output','/out/secrets.raw.json','--skip-dirs','.git','--skip-dirs','reports','/work'))
$scanExit = $LASTEXITCODE
try { Run python @('ci/sanitize_source_reports.py','--kind','secret','--input','reports/secrets.raw.json','--output','reports/secrets.json') }
finally { Remove-Item reports/secrets.raw.json -ErrorAction SilentlyContinue }
if ($scanExit -ne 0) { throw 'Secret scan failed or found a secret.' }
Run docker (@('run','--rm') + $mounts + @($trivy,'config','--severity','HIGH,CRITICAL','--exit-code','1','--format','json','--output','/out/iac.json','/work/devsecops/terraform'))
Run docker (@('run','--rm') + $mounts + @($trivy,'config','--severity','HIGH,CRITICAL','--exit-code','1','--format','json','--output','/out/dockerfile.json','/work/Dockerfile'))
