<#
.SYNOPSIS
    Fails a test job when another run has deployed to the environment since the deploy this run tests.

.DESCRIPTION
    pipeline/ude-tests.yml holds the ADO environment's exclusive lock for one stage, so no other run deploys while
    its jobs run. A rerun of failed jobs takes the lock again, though, perhaps after another run's deploy, and its tests
    would then report on that run's package. Run this first in every job that tests the environment.

    It reads the environment's deployment records (each job that took the lock, newest first) and finds the newest
    record of the deploy job (-DeployJobName). When that record belongs to -ExpectedDeployRunId, the package this run
    deployed is still the one on the environment, and the job goes on. Otherwise it fails and names the run that
    deployed since. A later deploy that failed or was cancelled also fails the check: a failed apply can leave part
    of a package behind.

    With no -ExpectedDeployRunId (a run that deployed nothing) the job tests whatever is deployed; the script only
    reports which run deployed it and exits 0.

    A check that cannot read the records fails the job too, so a check that did not run never reads as passed. The
    job needs SYSTEM_ACCESSTOKEN, and the build service identity needs Reader on the environment (Project Valid Users
    have it by default).

.EXAMPLE
    ./pipeline/scripts/Assert-EnvironmentNotRedeployed.ps1 -EnvironmentName nclouse-dev2 -ExpectedDeployRunId $(Build.BuildId)
#>
param(
    [Parameter(Mandatory)] [string] $EnvironmentName,
    [string] $ExpectedDeployRunId = '',
    [string] $DeployJobName       = 'Deploy_UDE',
    [string] $CollectionUri       = $env:SYSTEM_COLLECTIONURI,
    [string] $Project             = $env:SYSTEM_TEAMPROJECT,
    [string] $Token               = $env:SYSTEM_ACCESSTOKEN,
    [int]    $Top                 = 100
)
$ErrorActionPreference = 'Stop'

function Fail([string] $message) { Write-Host "##vso[task.logissue type=error]$message"; exit 1 }

if (-not $Token) { Fail "No access token (map SYSTEM_ACCESSTOKEN: `$(System.AccessToken) into the step), so it could not be checked that $EnvironmentName still has this run's package." }
$headers = @{ Authorization = "Bearer $Token" }
$base = "$($CollectionUri.TrimEnd('/'))/$([uri]::EscapeDataString($Project))/_apis"

try {
    # A deployment job knows its environment's id; look the environment up by id first, then by name
    $environment = $null
    if ($env:ENVIRONMENT_ID) {
        try { $environment = Invoke-RestMethod -Uri "$base/distributedtask/environments/$($env:ENVIRONMENT_ID)?api-version=7.1" -Headers $headers } catch { }
    }
    if (-not $environment.id) {
        $environment = @((Invoke-RestMethod -Uri "$base/distributedtask/environments?name=$([uri]::EscapeDataString($EnvironmentName))&api-version=7.1" -Headers $headers).value) |
            Where-Object { $_.name -eq $EnvironmentName } | Select-Object -First 1
    }
    if (-not $environment.id) {
        # Name the identity and what it can see, so the missing permission can be fixed
        $who = ''; $visible = ''
        try { $who = (Invoke-RestMethod -Uri "$($CollectionUri.TrimEnd('/'))/_apis/connectionData" -Headers $headers).authenticatedUser.providerDisplayName } catch { }
        try { $visible = (@((Invoke-RestMethod -Uri "$base/distributedtask/environments?api-version=7.1" -Headers $headers).value) | ForEach-Object { $_.name }) -join ', ' } catch { }
        Fail ("Environment '$EnvironmentName' (id '$($env:ENVIRONMENT_ID)') was not found, so it could not be checked that it still has this run's package. " +
              "The job runs as '$who', which can see these environments: [$visible]. Give it Reader on '$EnvironmentName' (Environments > $EnvironmentName > Security).")
    }
    $records = @((Invoke-RestMethod -Uri "$base/distributedtask/environments/$($environment.id)/environmentdeploymentrecords?top=$Top&api-version=7.1-preview.1" -Headers $headers).value)
} catch {
    $detail = $_.ErrorDetails.Message
    if (-not $detail) { $detail = $_.Exception.Message }
    Fail "Could not read the deployment records of $EnvironmentName ($detail), so it could not be checked that it still has this run's package. The build service identity needs Reader on the environment."
}

$deploys = @($records | Where-Object { $_.jobName -eq $DeployJobName } | Sort-Object { [long]$_.id } -Descending)
$latest = $deploys | Select-Object -First 1

function Describe($record) {
    "$($record.definition.name) run $($record.owner.id) ($($record.owner.name)), job started $($record.startTime), result $(if ($record.result) { $record.result } else { 'still running' })"
}

if (-not $ExpectedDeployRunId) {
    if ($latest) { Write-Host "This run deployed nothing; it tests what $EnvironmentName has: the last deploy was $(Describe $latest)." }
    else { Write-Host "This run deployed nothing, and none of the last $Top lock records of $EnvironmentName is a deploy." }
    exit 0
}

if (-not $latest) {
    Fail "None of the last $Top lock records of $EnvironmentName is a $DeployJobName job, so the deploy of run $ExpectedDeployRunId could not be found."
}

if ("$($latest.owner.id)" -eq "$ExpectedDeployRunId") {
    Write-Host "$EnvironmentName still has the package of run ${ExpectedDeployRunId}: no deploy since $(Describe $latest)."
    exit 0
}

# Another run deployed since; name its commit, so the reader can see whose package the environment now has
$deployedBuild = ''
try {
    $run = Invoke-RestMethod -Uri "$base/build/builds/$($latest.owner.id)?api-version=7.1" -Headers $headers
    $deployedBuild = " Its commit is $("$($run.sourceVersion)".Substring(0, [Math]::Min(7, "$($run.sourceVersion)".Length)))."
} catch { }

$ours = $deploys | Where-Object { "$($_.owner.id)" -eq "$ExpectedDeployRunId" } | Select-Object -First 1
$since = if ($ours) { " after this run's deploy ($(Describe $ours))" } else { '' }
Fail ("Another run deployed to $EnvironmentName$since`: $(Describe $latest).$deployedBuild " +
      "The environment no longer has the package this run tests, so this job runs no tests and the run promotes nothing. " +
      "To test this run's build again, start a new run once that run has finished.")
