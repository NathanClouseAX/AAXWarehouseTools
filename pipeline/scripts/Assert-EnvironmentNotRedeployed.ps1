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

    Some projects' job tokens can't read environments at all, whatever the environment's security grants (seen in
    MVP-FO). Then it checks this pipeline's own runs instead: it fails when another run of this pipeline started a
    deploy job after this run's deploy started. Only this pipeline deploys to the environment, so that answers the
    same question.

    A check that cannot read the records or the runs fails the job too, so a check that did not run never reads as
    passed. The job needs SYSTEM_ACCESSTOKEN.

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

function Get-DeployJob([string] $runId) {
    # The deploy job's timeline record: a Job whose identifier names -DeployJobName
    $timeline = Invoke-RestMethod -Uri "$base/build/builds/$runId/timeline?api-version=7.1" -Headers $headers
    @($timeline.records | Where-Object { $_.type -eq 'Job' -and "$($_.identifier)" -match "(^|\.)$([regex]::Escape($DeployJobName))(\.|$)" }) |
        Sort-Object { [datetime]$_.startTime } -Descending | Select-Object -First 1
}

function Assert-NoLaterDeployByPipeline {
    # Without the environment's records: fail when another run of this pipeline started a deploy after this run's
    # deploy started. Runs that deployed nothing have no deploy job, so they don't count.
    $definitionId = $env:SYSTEM_DEFINITIONID
    if (-not $ExpectedDeployRunId) {
        Write-Host "This run deployed nothing; it tests what $EnvironmentName has (the environment's deploy history can't be read here)."
        return
    }
    try {
        $ours = Get-DeployJob $ExpectedDeployRunId
        if (-not $ours.startTime) { Fail "The $DeployJobName job of run $ExpectedDeployRunId was not found, so it could not be checked that $EnvironmentName still has this run's package." }
        $since = ([datetime]$ours.startTime).ToUniversalTime().ToString('o')
        $runs = @((Invoke-RestMethod -Uri "$base/build/builds?definitions=$definitionId&minTime=$([uri]::EscapeDataString($since))&queryOrder=startTimeAscending&api-version=7.1" -Headers $headers).value)
    } catch {
        $detail = $_.ErrorDetails.Message
        if (-not $detail) { $detail = $_.Exception.Message }
        Fail "Could not read this pipeline's runs ($detail), so it could not be checked that $EnvironmentName still has this run's package."
    }
    foreach ($run in $runs | Where-Object { "$($_.id)" -ne "$ExpectedDeployRunId" }) {
        $theirs = $null
        try { $theirs = Get-DeployJob $run.id } catch { }
        if ($theirs.startTime -and [datetime]$theirs.startTime -gt [datetime]$ours.startTime) {
            Fail ("Run $($run.id) of this pipeline started a deploy to $EnvironmentName at $($theirs.startTime), after this run's deploy " +
                  "(started $($ours.startTime)). The environment may no longer have the package this run tests, so this job runs no tests " +
                  "and the run promotes nothing. To test this run's build again, start a new run once that run has finished.")
        }
    }
    Write-Host "$EnvironmentName still has the package of run ${ExpectedDeployRunId}: no run of this pipeline deployed since its deploy started at $($ours.startTime)."
}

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
        # Some projects' job tokens can't read environments at all, whatever the environment's security says.
        # Only this pipeline deploys to the environment, so its own runs tell the same story.
        Write-Host "The job can't read environment '$EnvironmentName' (id '$($env:ENVIRONMENT_ID)'); checking this pipeline's runs instead."
        Assert-NoLaterDeployByPipeline
        exit 0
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
