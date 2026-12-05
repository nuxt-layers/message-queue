#Requires -Version 7
[CmdletBinding()]
param([switch]$ProvisionPgmq)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development\owners\message_queue'
if (-not (Test-Path (Join-Path $dir 'roles-created'))) { throw 'Provision message_queue with infrastructure new-desktop-database-owner.ps1 first.' }
$ids = @(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-development' --filter 'label=com.docker.compose.service=postgres-app')
if ($ids.Count -ne 1) { throw 'Exactly one running development database required.' }
$id = $ids[0]
function Invoke-ScopedSql([string]$kind,[string]$sql) {
    $cred = Get-Content -Raw (Join-Path $dir "$kind.json") | ConvertFrom-Json
    if ($cred.user -ne "nl_message_queue_$kind" -or $cred.schema -ne 'message_queue' -or $cred.database -ne 'nuxt_layers' -or $cred.password -notmatch '^[a-f0-9]{64}$') { throw 'Invalid owner descriptor.' }
    # Password supplied over stdin; not arguments or logs. Separate login, not bootstrap SET ROLE.
    ($cred.password + "`n" + $sql) | docker exec -i $id sh -c 'IFS= read -r PGPASSWORD; export PGPASSWORD; exec psql -X -h 127.0.0.1 -U "$1" -d nuxt_layers -v ON_ERROR_STOP=1' sh $cred.user
}
if ($ProvisionPgmq) {
    Get-Content -Raw (Join-Path $root 'postgres/provision-pgmq.sql') | docker exec -i $id psql -X -U nuxt_bootstrap -d nuxt_layers -v ON_ERROR_STOP=1
}
Get-ChildItem (Join-Path $root 'postgres/migrations') -Filter '*.sql' | Sort-Object Name | ForEach-Object {
    Invoke-ScopedSql 'migration' (Get-Content -Raw $_.FullName)
}
Invoke-ScopedSql 'runtime' @'
DO $$ BEGIN
 IF current_user <> 'nl_message_queue_runtime' OR has_schema_privilege(current_user,'pgmq','USAGE') OR has_table_privilege(current_user,'message_queue.custody','SELECT') THEN RAISE EXCEPTION 'Runtime role isolation failed'; END IF;
END $$;
SELECT message_queue.history('mq-empty-fixture','deliveries',NULL,10);
'@
foreach ($fixture in @('postgres-custody.sql','postgres-delivery.sql','postgres-policy.sql')) {
    Get-Content -Raw (Join-Path $root "tests/$fixture") | docker exec -i $id psql -X -U nuxt_bootstrap -d nuxt_layers -v ON_ERROR_STOP=1
}
Write-Host 'PASS: local Message Queue migration, runtime identity and rollback-only PostgreSQL fixtures'
