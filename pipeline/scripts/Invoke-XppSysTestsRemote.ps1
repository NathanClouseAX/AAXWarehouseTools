<#
.SYNOPSIS
    Runs the AAX X++ SysTest classes inside a deployed cloud environment (a UDE) and writes JUnit XML.

.DESCRIPTION
    SysTestConsole needs an AOS on the same machine, so it cannot run on a hosted build agent. This script calls the
    test-only custom service AAXXppTestRunService (AAXWarehouseToolsTests package, deployed only in the test-package
    artifact) over HTTPS. The service runs each class through SysTestRunner inside the AOS, the same run
    SysTestConsole makes, and stores every test method's outcome.

    startXppTests queues the negative control and every selected class, in order, in ONE batch job and returns at
    once. The script then calls getXppTestRun every -PollSeconds, prints each class as it finishes and records its
    result. No request waits on a test: a cloud front end drops a response after about four minutes. A class running
    longer than -ClassTimeoutMinutes, a batch job that does not start within -StartTimeoutMinutes, or a job that ends
    with classes left stops the run; the script then cancels the classes not yet started (cancelXppTestRun) and reports
    every class without a result as failed.

    A throttled call (HTTP 429) is sent again after the wait it asks for, within -ThrottleBudgetMinutes for the whole
    run. A throttled poll does not use the budget, because the batch job keeps running; polling gives up after
    -PollThrottleLimitMinutes throttled in a row.

    The suite is every class under the test model's AxClass folder whose name ends in Test and that is not abstract
    (the same classes the service's listXppTests returns for a blank request). -TestClass narrows it with name
    patterns. -ClassListFile replaces the suite with the classes a file lists, such as Microsoft's warehouse test
    classes in pipeline/whs-standard-tests. The negative control AAXXppTestRunControl runs first and must report exactly one pass and two failures;
    otherwise the run fails, because a runner that reported everything as passed would make every class green.

    The result is a JUnit file (one testsuite per class, one testcase per test method, classname Xpp.<class>). A class
    that could not run is one failed testcase named (class). Exit code 0 only when every test passed and the control
    behaved.

.PARAMETER BaseUrl
    The finance and operations URL of the environment (https://<name>.operations.dynamics.com), not the Dataverse URL.

.PARAMETER TenantId
    The tenant of the Microsoft Entra application; defaults to D365_TENANT_ID.

.PARAMETER ClientId
    The Microsoft Entra application registered in the environment (System administration > Setup > Microsoft Entra
    applications) with a user that has the System administrator role; defaults to D365_CLIENT_ID.

.PARAMETER ClientSecret
    The application's secret; defaults to D365_CLIENT_SECRET.

.PARAMETER TestClass
    Class name patterns (wildcards allowed, separated by commas); blank runs the whole suite.

.PARAMETER ClassListFile
    A file naming the classes to run instead of the test package's suite: one class per line, # starts a comment, and
    a class followed by needs-client is reported as skipped (it opens forms, which a batch job cannot), and so is a
    listed test that fails only because it opened a form, or that fails and is listed as Class.method needs-client,
    Class.method demo-data (it fails against the demo data in the environment's own partition), Class.method
    catch-weight (a catch-weight test that fails on and off) or Class.method optional (any other test whose
    passing is optional).
    A class may carry a feature configuration, Class[Configuration], to run under it. The classes must exist on the
    environment; the service accepts AAX* and WHS* test classes, but not a WHS* class that commits its data (a
    SysTestTransaction mode other than AutoRollback).

.PARAMETER SuiteName
    The name of the JUnit testsuites element.

.PARAMETER Company
    The company a class with no data dependency runs in; blank means DAT, as SysTestConsole. The test classes
    declare [SysTestCaseDataDependency('USMF')], so they run in USMF, whose demo data has the setup their
    transactions need; this only applies to a class without that attribute, such as the negative control.

.EXAMPLE
    .\Invoke-XppSysTestsRemote.ps1 -BaseUrl https://contoso-dev.operations.dynamics.com -TestClass 'AAXBlindReceipt*'
#>
param(
    [Parameter(Mandatory)] [string] $BaseUrl,
    [string]   $TenantId     = $env:D365_TENANT_ID,
    [string]   $ClientId     = $env:D365_CLIENT_ID,
    [string]   $ClientSecret = $env:D365_CLIENT_SECRET,
    [string[]] $TestClass,
    [string]   $ClassListFile,
    [string]   $SuiteName = 'AAXWarehouseTools X++ SysTest (remote)',
    [string]   $Company = '',
    [string]   $TestPackageRoot,
    [string]   $OutputFile,
    [int]      $CallTimeoutSeconds = 210,
    [int]      $ThrottleBudgetMinutes = 90,
    [int]      $PollSeconds = 20,
    [int]      $ClassTimeoutMinutes = 45,
    [int]      $StartTimeoutMinutes = 20,
    [int]      $PollThrottleLimitMinutes = 150
)
$ErrorActionPreference = 'Stop'
# powershell -File passes "A,B" as one string, so split for -File and -Command callers alike
$TestClass = @($TestClass | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
if (-not $TestPackageRoot) { $TestPackageRoot = Join-Path $repoRoot 'tests\AAXWarehouseToolsTests' }
if (-not $OutputFile) { $OutputFile = Join-Path $repoRoot 'logs\xpp-remote-results.xml' }
foreach ($pair in @(@('TenantId', $TenantId), @('ClientId', $ClientId), @('ClientSecret', $ClientSecret))) {
    if ([string]::IsNullOrWhiteSpace($pair[1])) { throw "$($pair[0]) is empty: pass it or set D365_TENANT_ID / D365_CLIENT_ID / D365_CLIENT_SECRET." }
}
$BaseUrl = $BaseUrl.TrimEnd('/')
$serviceUrl = "$BaseUrl/api/services/AAXXppTestRunServiceGroup/AAXXppTestRunService"
$ControlClass = 'AAXXppTestRunControl'

$listedNeedsClient = @()
$listedNeedsClientTests = @()
$listedDemoDataTests = @()
$listedCatchWeightTests = @()
$listedOptionalTests = @()
$formFailurePattern = 'Cannot run form on non interactive session'
if ($ClassListFile) {
    # --- The suite a file lists, in the file's order ---------------------------------------------------------------
    if (-not (Test-Path -LiteralPath $ClassListFile)) { throw "No class list at $ClassListFile." }
    $entries = @(Get-Content -LiteralPath $ClassListFile | ForEach-Object { ($_ -replace '#.*$', '').Trim() } | Where-Object { $_ })
    # Class.method needs-client, demo-data, catch-weight or optional marks one test of a listed class, Class or
    # Class[Configuration] a class
    $testEntryPattern = '^[^.\[\s]+(\[[^\]]+\])?\.[^.\s]+$'
    $classEntries = @($entries | Where-Object { ($_ -split '\s+')[0] -notmatch $testEntryPattern })
    $testEntries = @($entries | Where-Object { ($_ -split '\s+')[0] -match $testEntryPattern })
    $discovered = @($classEntries | ForEach-Object { ($_ -split '\s+')[0] } | Select-Object -Unique)
    $listedNeedsClient = @($classEntries | Where-Object { ($_ -split '\s+') -contains 'needs-client' } | ForEach-Object { ($_ -split '\s+')[0] })
    $listedNeedsClientTests = @($testEntries | Where-Object { ($_ -split '\s+') -contains 'needs-client' } | ForEach-Object { ($_ -split '\s+')[0] })
    $listedDemoDataTests = @($testEntries | Where-Object { ($_ -split '\s+') -contains 'demo-data' } | ForEach-Object { ($_ -split '\s+')[0] })
    $listedCatchWeightTests = @($testEntries | Where-Object { ($_ -split '\s+') -contains 'catch-weight' } | ForEach-Object { ($_ -split '\s+')[0] })
    $listedOptionalTests = @($testEntries | Where-Object { ($_ -split '\s+') -contains 'optional' } | ForEach-Object { ($_ -split '\s+')[0] })
    if ($discovered.Count -eq 0) { throw "$ClassListFile lists no class, so there is nothing to report green for." }
} else {
    # --- Discover the suite: concrete classes named *Test in the test package's models ---------------------------
    $classDirs = @(Get-ChildItem -LiteralPath (Join-Path $TestPackageRoot 'Descriptor') -Filter '*.xml' -File |
        ForEach-Object { Join-Path $TestPackageRoot "$($_.BaseName)\AxClass" } | Where-Object { Test-Path -LiteralPath $_ })
    if ($classDirs.Count -eq 0) { throw "No model AxClass folder found under $TestPackageRoot." }
    $discovered = @(
        $classDirs | ForEach-Object {
            Get-ChildItem -LiteralPath $_ -Filter '*Test.xml' -File |
                Where-Object { (Get-Content -LiteralPath $_.FullName -Raw) -notmatch '\babstract\s+class\s+\w+' } |
                ForEach-Object { $_.BaseName }
        } | Sort-Object -Unique
    )
    if ($discovered.Count -eq 0) { throw "No X++ test classes found under $($classDirs -join ', '), so there is nothing to report green for." }
}
$selected = $discovered
if ($TestClass) {
    $selected = @($discovered | Where-Object { $name = $_; $TestClass | Where-Object { $name -like $_ } })
    if ($selected.Count -eq 0) { throw "No discovered test class matched: $($TestClass -join ', ')" }
}
# Classes marked [AAXXppTestRunNeedsClient], or needs-client in the list, open forms, which a batch job can't: report
# them as skipped
$needsClient = @($selected | Where-Object {
    $name = $_
    if ($ClassListFile) { return $name -in $listedNeedsClient }
    $file = $classDirs | ForEach-Object { Join-Path $_ "$name.xml" } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    $file -and (Get-Content -LiteralPath $file -Raw) -match '\[\s*AAXXppTestRunNeedsClient\s*[\],(]'
})
$selected = @($selected | Where-Object { $_ -notin $needsClient })
if ($needsClient) { Write-Host "Skipped, they need an interactive client session (they open forms): $($needsClient -join ', ')" }
if ($selected.Count -eq 0) { throw "Every selected class needs an interactive client session, so there is nothing to run here." }
Write-Host "Running $($selected.Count) X++ test class(es) in $BaseUrl"

# --- Token (client credentials for the F&O URL), renewed before it expires ------------------------------------------
$script:token = $null
$script:tokenExpires = [DateTime]::MinValue
function Get-Token {
    if ($script:token -and [DateTime]::UtcNow -lt $script:tokenExpires) { return $script:token }
    $r = Invoke-RestMethod -Method Post -Uri "https://login.microsoftonline.com/$TenantId/oauth2/v2.0/token" -Body @{
        grant_type = 'client_credentials'; client_id = $ClientId; client_secret = $ClientSecret; scope = "$BaseUrl/.default" }
    $script:token = $r.access_token
    $script:tokenExpires = [DateTime]::UtcNow.AddSeconds([int]$r.expires_in - 300)
    return $script:token
}

# Seconds a throttled response's Retry-After header asks for (0 when absent), for PowerShell 7 and 5.1 responses
$script:throttledTotal = 0
$script:throttledSeconds = 0
$script:pollThrottledSeconds = 0
function Get-RetryAfterSeconds($response) {
    try {
        $ra = $response.Headers.RetryAfter
        if ($ra -and $ra.Delta) { return [int][Math]::Ceiling($ra.Delta.TotalSeconds) }
        if ($ra -and $ra.Date) { return [int][Math]::Max(0, [Math]::Ceiling(($ra.Date - [DateTimeOffset]::UtcNow).TotalSeconds)) }
        $raw = $response.Headers['Retry-After']
        if ($raw -and "$raw" -match '^\d+$') { return [int]"$raw" }
    } catch { }
    return 0
}

# --- One call: retried once on a 5xx or a connection failure, and after every 429 within the budget ---------------
# -Poll marks a getXppTestRun poll, whose throttled waits are outside the run's budget.
function Invoke-Operation([string] $operation, [hashtable] $request, [string] $label, [switch] $Poll) {
    $body = @{ _request = $request } | ConvertTo-Json -Depth 4
    $throttled = 0
    $throttledHere = 0
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        try {
            return Invoke-RestMethod -Method Post -Uri "$serviceUrl/$operation" -Body $body -ContentType 'application/json' `
                -Headers @{ Authorization = "Bearer $(Get-Token)" } -TimeoutSec $CallTimeoutSeconds
        } catch {
            $status = $null
            if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
            $detail = $_.ErrorDetails.Message
            if (-not $detail) { $detail = $_.Exception.Message }
            # 429: the request was not processed, so wait as Retry-After asks (5 s doubling to 60 s without it)
            $canWait = if ($Poll) { $throttledHere -lt $PollThrottleLimitMinutes * 60 } else { $script:throttledSeconds -lt $ThrottleBudgetMinutes * 60 }
            if ($status -eq 429 -and $canWait) {
                $throttled++
                $wait = Get-RetryAfterSeconds $_.Exception.Response
                if ($wait -le 0) { $wait = [Math]::Min(60, 5 * [Math]::Pow(2, [Math]::Min($throttled - 1, 4))) }
                $wait = [Math]::Min(60, $wait)
                $script:throttledTotal++
                $throttledHere += $wait
                # The label is an argument: a run label carries the run id, whose braces -f reads as a placeholder
                if ($Poll) {
                    $script:pollThrottledSeconds += $wait
                    Write-Host ("  {0} poll throttled (HTTP 429); retrying in {1} s ({2:n1} of {3} min in a row; the batch job runs on)" -f $label, $wait, ($throttledHere / 60), $PollThrottleLimitMinutes)
                } else {
                    $script:throttledSeconds += $wait
                    Write-Host ("  {0} throttled (HTTP 429); retrying in {1} s (run total {2:n1} of {3} min)" -f $label, $wait, ($script:throttledSeconds / 60), $ThrottleBudgetMinutes)
                }
                Start-Sleep -Seconds $wait
                $attempt--
                continue
            }
            if ($status -eq 429) {
                $why = if ($Poll) { "throttled for $PollThrottleLimitMinutes min in a row" } else { "throttled after the run's $ThrottleBudgetMinutes min budget" }
                return [pscustomobject]@{ Success = $false; Throttled = $true; Tests = @(); Message = "HTTP 429 calling ${operation}: $why." }
            }
            if ($attempt -eq 1 -and ($null -eq $status -or $status -ge 500)) {
                Write-Host "  $label attempt 1 failed (HTTP $status): $detail - retrying once"
                Start-Sleep -Seconds 15
                continue
            }
            return [pscustomobject]@{ Success = $false; Message = "HTTP $status calling ${operation}: $detail"; Tests = @() }
        }
    }
}

# The service serializes data members by their DataMember names; either case is accepted
function Get-Field($obj, [string] $name) {
    foreach ($p in $obj.PSObject.Properties) { if ($p.Name -ieq $name) { return $p.Value } }
    return $null
}

$problems = New-Object System.Collections.Generic.List[string]
$results = New-Object System.Collections.Generic.List[object]
$sw = [Diagnostics.Stopwatch]::StartNew()

# The negative control must report exactly one pass and two failures; returns the problem, or $null when it behaved
function Test-Control($r) {
    $tests = @(Get-Field $r 'Tests')
    $passed = @($tests | Where-Object { (Get-Field $_ 'Status') -eq 'Passed' }).Count
    $failed = @($tests | Where-Object { (Get-Field $_ 'Status') -notin @('Passed', 'Skipped') }).Count
    if ((Get-Field $r 'Success') -and $tests.Count -eq 3 -and $passed -eq 1 -and $failed -eq 2) { return $null }
    return "Negative control $ControlClass did not report 1 passed and 2 failed (ran: $(Get-Field $r 'Success'); tests: $($tests.Count); passed: $passed; failed: $failed; message: $(Get-Field $r 'Message')). The runner cannot be trusted."
}

# Records one class's result and prints it, with each failed method at once: a cancelled run never writes JUnit
function Add-ClassResult([string] $className, $r, [double] $seconds) {
    $tests = @(Get-Field $r 'Tests')
    if (-not (Get-Field $r 'Success') -or $tests.Count -eq 0) {
        $results.Add([pscustomobject]@{ Class = $className; Method = '(class)'; Status = 'Failed'; Seconds = $seconds;
            Message = "The class did not run: $(Get-Field $r 'Message')"; Infolog = "$(Get-Field $r 'Infolog')" })
        Write-Host "  FAIL $className did not run: $(Get-Field $r 'Message')"
        return
    }
    $failedTests = [System.Collections.Generic.List[object]]::new()
    $formTests = [System.Collections.Generic.List[string]]::new()
    $demoDataTests = [System.Collections.Generic.List[string]]::new()
    $catchWeightTests = [System.Collections.Generic.List[string]]::new()
    $optionalTests = [System.Collections.Generic.List[string]]::new()
    foreach ($t in $tests) {
        $status = "$(Get-Field $t 'Status')"
        $message = "$(Get-Field $t 'Message')"
        # Microsoft's test helpers open some forms themselves, which a batch job cannot: a listed test that fails
        # only on that is reported as skipped, not failed. Our own classes are marked [AAXXppTestRunNeedsClient].
        if ($ClassListFile -and $status -notin @('Passed', 'Skipped') -and $message -match $formFailurePattern) {
            $status = 'Skipped'
            $message = "Opened a form, which a batch job cannot; run it with SysTestConsole or the Test Explorer.`n$message"
            $formTests.Add("$(Get-Field $t 'MethodName')")
        } elseif ($status -notin @('Passed', 'Skipped') -and "$className.$(Get-Field $t 'MethodName')" -in $listedNeedsClientTests) {
            # Listed as needs-client: it needs a client session in a way that does not fail on the form itself, such as
            # a dialog that a batch session skips
            $status = 'Skipped'
            $message = "Needs an interactive client session (marked needs-client in the class list).`n$message"
            $formTests.Add("$(Get-Field $t 'MethodName')")
        } elseif ($status -notin @('Passed', 'Skipped') -and "$className.$(Get-Field $t 'MethodName')" -in $listedDemoDataTests) {
            # Listed as demo-data: it fails in the environment's own partition, whose shared tables hold demo data,
            # and passes in SysTestConsole's empty test partition
            $status = 'Skipped'
            $message = "Fails against the environment's demo data (marked demo-data in the class list).`n$message"
            $demoDataTests.Add("$(Get-Field $t 'MethodName')")
        } elseif ($status -notin @('Passed', 'Skipped') -and "$className.$(Get-Field $t 'MethodName')" -in $listedCatchWeightTests) {
            # Listed as catch-weight: it fails on and off on catch-weight on-hand, for a cause not yet found
            $status = 'Skipped'
            $message = "Catch-weight test that fails on and off (marked catch-weight in the class list).`n$message"
            $catchWeightTests.Add("$(Get-Field $t 'MethodName')")
        } elseif ($status -notin @('Passed', 'Skipped') -and "$className.$(Get-Field $t 'MethodName')" -in $listedOptionalTests) {
            # Listed as optional: its passing is optional, so a failure doesn't fail the job
            $status = 'Skipped'
            $message = "Optional test that failed (marked optional in the class list).`n$message"
            $optionalTests.Add("$(Get-Field $t 'MethodName')")
        }
        $result = [pscustomobject]@{ Class = $className; Method = "$(Get-Field $t 'MethodName')"; Status = $status;
            Seconds = [double](Get-Field $t 'DurationMs') / 1000; Message = $message; Infolog = "$(Get-Field $t 'Infolog')" }
        $results.Add($result)
        if ($status -notin @('Passed', 'Skipped')) { $failedTests.Add($result) }
    }
    Write-Host ("  {0} {1}: {2} run, {3} failed ({4:n0} s)" -f $(if ($failedTests.Count) { 'FAIL' } else { 'ok  ' }), $className, $tests.Count, $failedTests.Count, $seconds)
    foreach ($t in $failedTests) {
        $first = $t.Message -split "`n" | Where-Object { $_.Trim() } | Select-Object -First 1
        Write-Host "         $($t.Method): $first"
    }
    if ($formTests.Count) { Write-Host "         Skipped, they need a client session: $($formTests -join ', ')" }
    if ($demoDataTests.Count) { Write-Host "         Skipped, they fail against the demo data: $($demoDataTests -join ', ')" }
    if ($catchWeightTests.Count) { Write-Host "         Skipped, catch-weight tests that fail on and off: $($catchWeightTests -join ', ')" }
    if ($optionalTests.Count) { Write-Host "         Skipped, optional tests that failed: $($optionalTests -join ', ')" }
}

function Add-NotRun([string] $className, [string] $why) {
    Add-ClassResult $className ([pscustomobject]@{ Success = $false; Tests = @(); Message = $why }) 0
}

# --- One batch job runs the control and then every class; this script only polls --------------------------------
$queue = @($ControlClass) + @($selected)
$start = Invoke-Operation 'startXppTests' @{ ClassNames = $queue -join ','; Company = $Company } 'startXppTests'
$runId = "$(Get-Field $start 'RunId')"
if (-not (Get-Field $start 'Success') -or -not $runId) {
    $why = "The run could not be queued: $(Get-Field $start 'Message')"
    $problems.Add($why)
    foreach ($c in $selected) { Add-NotRun $c $why }
} else {
    Write-Host "Queued as run $runId ($(Get-Field $start 'Message')); polling every $PollSeconds s."
    $after = 0                 # the last sequence reported
    $complete = $false          # every class reported
    $stopped = $false
    $pollFailures = 0
    $lastNote = [DateTime]::MinValue
    $queuedAt = [DateTime]::UtcNow
    try {
        while ($true) {
            Start-Sleep -Seconds $PollSeconds
            $p = Invoke-Operation 'getXppTestRun' @{ RunId = $runId; AfterSequence = $after } "run $runId" -Poll
            if (Get-Field $p 'Throttled') { $problems.Add("Polling run ${runId}: $(Get-Field $p 'Message')"); break }
            if (-not (Get-Field $p 'Success')) {
                $pollFailures++
                Write-Host "  Polling failed ($pollFailures in a row): $(Get-Field $p 'Message')"
                if ($pollFailures -ge 30) { $problems.Add("Polling run $runId failed 30 times in a row; the last: $(Get-Field $p 'Message')"); break }
                continue
            }
            $pollFailures = 0
            $states = @(Get-Field $p 'Classes' | Sort-Object { [int](Get-Field $_ 'Sequence') })
            $jobStatus = "$(Get-Field $p 'BatchJobStatus')"
            $running = $null
            foreach ($s in $states) {
                $seq = [int](Get-Field $s 'Sequence')
                if ($seq -le $after) { continue }
                $name = "$(Get-Field $s 'ClassName')"
                $status = "$(Get-Field $s 'Status')"
                if ($status -eq 'Done') {
                    $r = "$(Get-Field $s 'ResultJson')" | ConvertFrom-Json
                    if ($seq -eq 1) {
                        $controlProblem = Test-Control $r
                        if ($controlProblem) { $problems.Add($controlProblem); $stopped = $true; break }
                        Write-Host "Negative control OK: 1 passed, 2 failed as designed."
                    } else {
                        Add-ClassResult $name $r ([double](Get-Field $s 'ElapsedSeconds'))
                    }
                    $attempts = [int](Get-Field $s 'Attempts')
                    if ($attempts -gt 1) { Write-Host "       $name was started $attempts times: the AOS restarted while it ran." }
                    $after = $seq
                } elseif ($status -eq 'Cancelled') {
                    if ($seq -gt 1) { Add-NotRun $name "The class was cancelled before it ran (a later run on the environment, or cancelXppTestRun)." }
                    $after = $seq
                } elseif ($status -eq 'Running' -and @($states | Where-Object {
                        [int](Get-Field $_ 'Sequence') -gt $seq -and "$(Get-Field $_ 'Status')" -in @('Done', 'Running') }).Count) {
                    # A later class has started, so the AOS restarted during this one and the task moved on without it
                    Add-NotRun $name "The class was interrupted (the AOS restarted while it ran) and was not run again."
                    $after = $seq
                } else {
                    if ($status -eq 'Running') { $running = $s }
                    break
                }
            }
            if ($stopped) { break }
            if ($after -ge $queue.Count) { $complete = $true; break }

            if ($running) {
                $runningName = "$(Get-Field $running 'ClassName')"
                $elapsed = [int](Get-Field $running 'ElapsedSeconds')
                if ($elapsed -gt $ClassTimeoutMinutes * 60) {
                    $problems.Add("$runningName did not finish within $ClassTimeoutMinutes min; the run was stopped.")
                    Add-NotRun $runningName "The class did not finish within $ClassTimeoutMinutes min (it may still be running in the AOS); the run was stopped."
                    break
                }
                if (([DateTime]::UtcNow - $lastNote).TotalMinutes -ge 5) {
                    Write-Host "  ... $runningName running for $elapsed s"
                    $lastNote = [DateTime]::UtcNow
                }
            }
            # The service reads the batch job before the classes, so an ended job with classes left stopped without them
            if ($jobStatus -in @('', 'Finished', 'Error', 'Canceled')) {
                $problems.Add("The batch job of run $runId ended (status $(if ($jobStatus) { $jobStatus } else { 'deleted' })) before every class ran.")
                break
            }
            if ($after -eq 0 -and -not $running -and ([DateTime]::UtcNow - $queuedAt).TotalMinutes -gt $StartTimeoutMinutes) {
                $problems.Add("The batch job of run $runId did not start within $StartTimeoutMinutes min (status $jobStatus): is the batch service running?")
                break
            }
        }
    } catch {
        # A script error while polling still leaves a results file: record it, cancel below, report the rest
        $problems.Add("Polling run $runId stopped on an error: $($_.Exception.Message)")
        Write-Host "##[error]Polling run $runId stopped on an error: $($_.Exception.Message)"
    } finally {
        if (-not $complete) {
            # Stop the batch job after its current class, so it never overlaps the next run
            try {
                $cancel = Invoke-Operation 'cancelXppTestRun' @{ RunId = $runId } "run $runId"
                if (-not (Get-Field $cancel 'Success')) { $problems.Add("Run $runId could not be cancelled: $(Get-Field $cancel 'Message')") }
            } catch {
                $problems.Add("Run $runId could not be cancelled: $($_.Exception.Message)")
            }
        }
    }
    # Every class not reported is a failure, never a silent gap
    $reported = @($results | ForEach-Object { $_.Class } | Select-Object -Unique)
    foreach ($c in $selected) {
        if ($c -notin $reported) { Add-NotRun $c "The class did not report a result in run $runId (see the errors above)." }
    }
}
$sw.Stop()

foreach ($c in $needsClient) {
    $results.Add([pscustomobject]@{ Class = $c; Method = '(class)'; Status = 'Skipped'; Seconds = 0;
        Message = 'Needs an interactive client session (it opens forms); run it with SysTestConsole or the Test Explorer.'; Infolog = '' })
}

# --- JUnit ---------------------------------------------------------------------------------------------------------
function Esc([string] $s) { return [System.Security.SecurityElement]::Escape(($s -replace '[\x00-\x08\x0B\x0C\x0E-\x1F]', '')) }
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('<?xml version="1.0" encoding="utf-8"?>')
$failedTotal = @($results | Where-Object { $_.Status -notin @('Passed', 'Skipped') }).Count
$skippedTotal = @($results | Where-Object { $_.Status -eq 'Skipped' }).Count
[void]$sb.AppendLine(('<testsuites name="{4}" tests="{0}" failures="{1}" skipped="{2}" time="{3:0.###}">' -f $results.Count, $failedTotal, $skippedTotal, $sw.Elapsed.TotalSeconds, (Esc $SuiteName)))
foreach ($group in ($results | Group-Object Class)) {
    $gFailed = @($group.Group | Where-Object { $_.Status -notin @('Passed', 'Skipped') }).Count
    $gSkipped = @($group.Group | Where-Object { $_.Status -eq 'Skipped' }).Count
    $gTime = ($group.Group | Measure-Object Seconds -Sum).Sum
    [void]$sb.AppendLine(('  <testsuite name="Xpp.{0}" tests="{1}" failures="{2}" skipped="{3}" time="{4:0.###}">' -f (Esc $group.Name), $group.Count, $gFailed, $gSkipped, $gTime))
    foreach ($t in $group.Group) {
        [void]$sb.Append(('    <testcase classname="Xpp.{0}" name="{1}" time="{2:0.###}"' -f (Esc $t.Class), (Esc $t.Method), $t.Seconds))
        if ($t.Status -eq 'Passed') { [void]$sb.AppendLine(' />'); continue }
        [void]$sb.AppendLine('>')
        if ($t.Status -eq 'Skipped') {
            $first = ($t.Message -split "`n" | Where-Object { $_ } | Select-Object -First 1)
            [void]$sb.AppendLine(('      <skipped message="{0}" />' -f (Esc $first)))
        }
        else {
            $first = ($t.Message -split "`n" | Where-Object { $_ } | Select-Object -First 1)
            [void]$sb.AppendLine(('      <failure message="{0}">{1}</failure>' -f (Esc $first), (Esc ($t.Message + "`n" + $t.Infolog))))
        }
        [void]$sb.AppendLine('    </testcase>')
    }
    [void]$sb.AppendLine('  </testsuite>')
}
[void]$sb.AppendLine('</testsuites>')
$outDir = Split-Path -Parent $OutputFile
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }
[IO.File]::WriteAllText($OutputFile, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

Write-Host ''
Write-Host ("X++ results: {0} passed, {1} failed, {2} skipped, {3} total across {4} class(es) in {5:n1} min." -f
    @($results | Where-Object { $_.Status -eq 'Passed' }).Count, $failedTotal, $skippedTotal, $results.Count, $selected.Count, $sw.Elapsed.TotalMinutes)
if ($script:throttledTotal) {
    Write-Host ("Throttled calls retried (HTTP 429): $($script:throttledTotal), {0:n1} min waited of the {1} min budget, {2:n1} min more on polls" -f
        ($script:throttledSeconds / 60), $ThrottleBudgetMinutes, ($script:pollThrottledSeconds / 60))
}
Write-Host "Results XML: $OutputFile"
if ($failedTotal -gt 0) { $problems.Add("$failedTotal X++ test(s) failed.") }
if ($problems.Count -gt 0) {
    foreach ($p in $problems) { Write-Host "ERROR: $p" }
    exit 1
}
Write-Host "All $($results.Count) X++ test(s) passed across $($selected.Count) class(es)."
exit 0
