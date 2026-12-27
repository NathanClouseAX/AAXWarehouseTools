# AAX Warehouse Tools — UDE Test Pipeline

The UDE test pipeline runs the X++ test suite (the `AAXWarehouseToolsTests` package, 27 test classes) in the cloud. After each successful build of `main` it deploys the build's test package to the unified developer environment (UDE) **nclouse-dev2**, runs every test class there, then runs Microsoft's own warehouse receiving and picking test classes against our extensions, publishes the results to the run's **Tests** tab and, when everything passed, hands the build to the UAT deploy. It runs in the **MVP-FO** Azure DevOps project beside the build and deploy pipelines. See also the [build pipeline guide](BuildPipeline.md) and the [deploy pipeline guide](DeployPipeline.md).

```
build (NathanClouseAX.AAXWarehouseTools, azure-pipelines.yml)       drop + test-package
  -> AAXWarehouseTools - UDE tests (pipeline/ude-tests.yml)          deploy test-package, X++ tests, Microsoft WHSTests, Promote
  -> AAXWarehouseTools - Deploy UAT (pipeline/deploy-uat.yml)        the tested build's drop on nclouse-uat
```

## What is in the repository

| File | Purpose |
|---|---|
| `pipeline/ude-tests.yml` | The pipeline: deploy the test package, wait for the UDE, run the X++ tests, publish the results, promote. |
| `pipeline/xpp-test-job.yml` | One test job (wait for the UDE, run a set of classes, publish, fail on any failure), used for our classes and for each set of Microsoft's. |
| `pipeline/whs-standard-tests/receiving.txt`, `outbound.txt` | Microsoft's warehouse scenario test classes (package `WHSTests`) the pipeline runs: 41 receiving and 94 picking and outbound classes, 134 runs once each class runs under each of its feature configurations (7 shipment order runs and one return order class are commented out). |
| `pipeline/scripts/Invoke-XppSysTestsRemote.ps1` | Starts the test run on the UDE, polls it and writes the JUnit results. |
| `pipeline/scripts/Assert-EnvironmentNotRedeployed.ps1` | Fails the test job when another run has deployed to the UDE since this run's deploy. |
| `tests/AAXWarehouseToolsTests` | The test package: the test classes and the remote test runner (`AAXXppTestRun*` objects). Its project, `Projects/AAXWarehouseToolsTests/AAXWarehouseToolsTests.rnrproj`, is what the build compiles. |
| `azure-pipelines.yml` | The build. After the `drop` it compiles the test package and publishes the `test-package` artifact: every package of the `drop` plus `AAXWarehouseToolsTests`. A deployment replaces an environment's custom packages, so the UDE gets all of them. |

## How it runs

1. The build pipeline finishes a successful build of `main` and triggers this pipeline. The run checks out the same commit as the build, so the test classes it runs match the deployed package.
2. **Test** stage, one hold of the `nclouse-dev2` environment's exclusive lock:
   - **Deploy test package** downloads the build's `test-package` artifact, checks the `nclouse-dev2` service connection and deploys the package with `PowerPlatformDeployPackage@2`, waiting up to 4 hours for it to apply.
   - **X++ tests** checks that no other run has deployed since, waits until the UDE's OData endpoint answers (and prints the UDE's F&O versions), then runs `Invoke-XppSysTestsRemote.ps1`, publishes the JUnit file and fails unless every class ran and passed.
   - **Microsoft receiving classes**, then **Microsoft picking and outbound classes** (when `standardWhsTests` is on): the same job for the classes in `pipeline/whs-standard-tests`. They run after ours whether ours passed or failed, so one run reports both, and a failure fails the stage like one of ours. Two jobs keep each within the hosted job limit; together they take about 3 to 4 hours.
3. **Promote** stage, only in a full run (deploy on, class filter `*`, `standardWhsTests` on) and only when the Test stage passed: republishes the build's `drop` artifact unchanged as this run's `drop` and tags the build `ude-passed`. The UAT deploy triggers on this stage and deploys that `drop`.

### The remote X++ runner

SysTestConsole needs an AOS on the same machine, so it can't run against a cloud environment. The test package carries a test-only custom service instead:

| Object | Role |
|---|---|
| `AAXXppTestRunService` (service group `AAXXppTestRunServiceGroup`) | The operations: `startXppTests`, `getXppTestRun`, `cancelXppTestRun`, `runXppTests`, `listXppTests`, `getHostVersions`. |
| `AAXXppTestRunTask` | The batch task that runs the queued classes one after another. |
| `AAXXppTestRunClass` | One row per class of a run: status, attempts, timings and the result as JSON. Rows older than a week are deleted when a run starts. |
| `AAXXppTestRunListener`, `AAXXppTestRunResult`, `AAXXppTestRunTestInfo`, ... | The in-memory SysTest listener and the data contracts. |
| `AAXXppTestRunControl` | The negative control: one method passes, one fails an assertion, one throws. |

1. `startXppTests` queues the negative control and every selected class in **one batch job** and returns at once. `ClassNames` takes names and patterns (`AAXBlindReceipt*`). On the service a pattern matches every concrete `AAX*Test` class on the environment, so the tests of the other AAX packages too; the script therefore sends an explicit list: the classes named `*Test` in the repository's test package, narrowed by `classFilter`.
2. The batch task runs each class through `SysTestRunner`, the run SysTestConsole makes (each class's own suite, transaction mode and data dependencies), and stores every test method's result.
3. The script polls `getXppTestRun` every 20 seconds and writes JUnit with the classname `Xpp.<class>`.
4. The control runs first and must report one pass and two failures; otherwise the run fails, because a runner that reported everything as passed would make every class green.

**Company.** Every test class declares `[SysTestCaseDataDependency('USMF')]`, so it runs in **USMF**, both here and with SysTestConsole on a development VM. USMF's demo data has the setup the tests' transactions rely on (pricing, sales and purchase order setup, released products); the near-empty DAT company doesn't, and newer versions refuse some of those transactions there. Each test still creates its own records and rolls them back.

**Forms.** A class marked `[AAXXppTestRunNeedsClient]` opens forms, which a batch job can't. The script reports it as skipped; run it with SysTestConsole or the Test Explorer.

**Microsoft's classes.** `-ClassListFile` replaces the suite with the classes a file lists, in the file's order. In `pipeline/whs-standard-tests` a class followed by `needs-client` drives forms through form adaptors and is reported as skipped (19 of the 135). Some of Microsoft's test helpers also open forms, such as `AtlEntityWHSLoad.createPackingStructure`; SysTestConsole on a development VM can, a batch job can't. So in a class list run, a test that fails only with "Cannot run form on non interactive session" is reported as skipped, with that reason, and the class's other tests still count (33 tests in 12 receiving classes in UDE run 5071). A test listed as `Class.method needs-client` is reported as skipped when it fails: two receiving tests build their packing structure through a SysOperation dialog, which a batch session skips without an error, so they fail later on a missing unit structure.

**Feature configurations.** 32 of the classes declare `[SysTestFeatureConfiguration]` attributes, such as the two warehouse inventory transaction mechanisms; Microsoft runs such a class once per configuration. The lists name each run as SysTest writes it, `Class[Configuration]`, and the service builds that suite with `SysTestRunner::createSuiteForClass`, which applies the configuration. Run without one, a class gets the environment's own mix of settings, which it was not written for: `WHSImmediateReplenishmentSplitPickPutScenarioTest` fails a method that way and passes under its configurations. `AAXXppTestRunClass.ClassName` holds 255 characters, as these names run to 120. SysTestConsole cuts test names at 81 characters, so a longer one runs no tests there.

The framework keeps the last class's test state in a static (`SysTestCaseDependencyAttributeManager`), keyed by class name without the configuration, and refuses a second configuration for it: "Cannot set test feature configuration X because Y is already set". SysTestConsole starts each run in a new process, but the batch job runs `Class[A]` then `Class[B]` in one session, so the service clears that state before each class with `SysTestCaseDependencyAttributeManager::setAttributeManager(null)` (248 tests failed this way in UDE run 5071). A suite whose setup throws also skips the framework's cleanup (`OnCleanupDataCompleted` returns early with an exception on the stack), so data and configuration it changed can break the classes after it.

**Unified pricing management.** A UDE has unified pricing management on, and with it every sales order line wants an enabled pricing tree; Microsoft's classes were written for environments without it and set none up ("Cannot find enabled pricing tree", 569 tests in UDE run 5071). For a `WHS*` class the service switches `GUPUnifiedPricingFeature` and `GUPGlobalEnableFeature` off for the run's session, the way `SysTestFeatureState` overrides a feature for a test (`FeatureExposureTestUtility::InjectFeatureState`), and restores them afterwards; feature management on the environment is unchanged. It calls the test utility by reflection, so the test package needs no reference to its assembly. Our own classes run with the environment's pricing.

`WHSRFReturnOrderReceiveScenarioTest` is commented out: its setup changes unit `pl` without selecting it for update, which only works where the class creates `pl` itself, not where it already exists, as on a UDE.

**Catch-weight tests.** Tests that reserve or pick a catch-weight item sometimes fail with "*item*: 10.00 cannot be reserved because only 0.00 are available in the inventory" or "Physical on-hand/2 cannot be picked because only 0 is/are available", though the test has just added that on-hand. They are left in the lists and block UAT when they fail. On a development VM they failed in one run of the full lists (32 receiving and 15 picking and outbound tests, the same 27 receiving tests as in UDE run 5071) and passed in every run after it, including the full receiving list again, with no change to code or lists. `WHSTransferOrderMixedLPReceivingCWScenarioTest` passed on its own, failed twice after `WHSTransferOrderBatchBelowLicensePlateReceivingScenarioTest`, then passed after it three times in a row. The cause is not unified pricing, not the `WHSCatchWeight` configuration key (on before the runs) and not the framework's caches (cleared on every rollback). It depends on database state that the tests' rollbacks leave behind; inventory dimensions, which `InventDim` creates on a separate connection that outlives the rollback, are the likeliest candidate. When only these tests fail, rerun the failed jobs before looking for a regression.

The shipment order configurations (`AtlWHSInboundShipmentOrderConfiguration`, `AtlWHSOutboundShipmentOrderConfiguration`) are commented out of the lists. They switch on `WhsWarehouseOrdersConfigurationFeature` through a delegate that only Microsoft's `WarehouseOrdersTests` package fills. That package isn't installed alongside `WHSTests`, so every test under them failed in setup with "Missing parameter ... SysTestFeatureState ... _feature" (137 tests on the development VM). Both classes are internal, so our package can't fill the delegate itself.

**Data-driven tests.** A method decorated with `[SysTestRow]` takes parameters, and a class's own suite only takes methods without them, so SysTestConsole and `SysTestRunner` skip its rows without a word. The service adds each active row to the class's suite as `method#row`, the name SysTest runs a row by and the way Visual Studio runs it, and lists them the same way. Six listed classes have rows; two of them, `WHSWaveTemplateWarehouseGroupScenarioTest` and `WHSOutboundSortingContainerWarehouseGroupScenarioTest`, have nothing else.

The lists hold the concrete `WHSTests` classes whose names match receiving, purchase order, load, inbound, picking, sales order, outbound, cluster, wave or shipping; edit them to add or drop classes.

No request waits on a test: a cloud front end drops a response after about four minutes. Only concrete `SysTestCase` classes run: `AAX*` classes by name or pattern, and Microsoft's `WHS*` classes by name. No privilege grants the operations, so only a system administrator can call them.

| Runner setting | Default | Meaning |
|---|---|---|
| `-ClassTimeoutMinutes` | 45 | A class running longer stops the run; the classes not yet started are cancelled |
| `-StartTimeoutMinutes` | 20 | The batch job must start within this |
| `-ThrottleBudgetMinutes` | 90 | Total time the run may wait on HTTP 429 for its calls |
| `-PollThrottleLimitMinutes` | 150 | Polls throttled this long in a row make the runner give up; poll waits don't use the budget |
| AOS restart | | The batch task is retryable and resumes: Done classes aren't repeated, an interrupted class runs once more, a second interruption reports it as failed |

### Parameters for manual runs

| Parameter | Default | Meaning |
|---|---|---|
| `deploy` | true | Off tests what is already deployed |
| `classFilter` | `*` | Class name patterns, separated by commas, such as `AAXWHSLabel*,AAXBlindReceiptBillToTest` |
| `standardWhsTests` | true | Then run Microsoft's warehouse receiving and picking classes (about 3 to 4 hours). It doesn't follow `classFilter`; turn it off for a quick run |
| `environmentName` | `nclouse-dev2` | The ADO environment (lock and history) |
| `serviceConnectionName` | `nclouse-dev2` | The Power Platform service connection to the UDE's Dataverse URL |
| `environmentUrl` | blank | The UDE's finance and operations URL; blank uses `D365_ENVIRONMENT_URL` from the variable group |
| `maxDeployWaitMinutes` | 240 | |
| `readinessTimeoutMinutes` | 45 | |

A run with deploy off, a class filter other than `*` or `standardWhsTests` off has no Promote stage, so it never reaches UAT. To test and promote an earlier build, run the pipeline manually and pick the build under **Resources**.

## One-time setup

Names in bold are the ones the YAML expects. Values (URLs, ids, secrets) live in Azure DevOps and the environments, never in the repository.

1. **The UDE.** In the Power Platform admin center, create the environment **nclouse-dev2**: type Sandbox, the Finance and Operations developer template with developer tools and demo data on, on the F&O version the build packages in `pipeline/packages.config` target or newer. It must run the batch service (every UDE does). Note its two URLs: the **Dataverse URL** (`https://<org>.crm.dynamics.com`, the admin center's *Environment URL*) and the **finance and operations URL** (`https://<org>.operations.dynamics.com`). With an automatic domain both carry the org name, not the environment name. Keep developers off this UDE while runs use it: stopping a debugger restarts the runtime.
2. **Power Platform service connection** **nclouse-dev2** in MVP-FO (Project settings > Service connections > New > Power Platform), pointing at the **Dataverse URL**, with an app registration and client secret. In the UDE's Dataverse environment that app must be an **application user** with the **System Administrator** role (admin center > environment > Settings > Users + permissions > Application users).
3. **Test service principal.** An app registration with a client secret (it may be the same app as step 2). In the UDE's finance and operations app open **System administration > Setup > Microsoft Entra applications** and add its client id, mapped to a user with the **System administrator** role. The runner's operations have no privilege, so nothing less works.
4. **Variable group** **AAXWarehouseTools-Test-Auth** in MVP-FO (Pipelines > Library), the same shape as `Lattice-Test-Auth`:
   - `D365_TENANT_ID` — the tenant of the test app
   - `D365_CLIENT_ID` — its client id
   - `D365_CLIENT_SECRET` — its secret (mark it secret)
   - `D365_ENVIRONMENT_URL` — the **finance and operations URL** of nclouse-dev2, `https://<org>.operations.dynamics.com`. This is where the F&O URL goes; it is not the Dataverse URL.
5. **ADO environment** **nclouse-dev2** in MVP-FO (Pipelines > Environments > New environment, no resource), then **Approvals and checks > Exclusive lock**. The lock keeps the UDE for one run from its deploy to its last test. The build service needs Reader on it (Project Valid Users have it by default) for the redeploy check.
6. **Register the pipeline.** Pipelines > New pipeline > **GitHub** > the repository > **Existing Azure Pipelines YAML file** > `/pipeline/ude-tests.yml`. Save it, then rename it to exactly **AAXWarehouseTools - UDE tests**: the deploy pipeline's `source:` uses that name.
7. **Authorize resources.** The pipeline needs the `nclouse-dev2` environment, the `nclouse-dev2` service connection and the `AAXWarehouseTools-Test-Auth` variable group: grant them on each resource's **Security > Pipeline permissions**, or approve the prompts on the first run.
8. **Optional:** give the MVP-FO Build Service **Update build information** on the build pipeline, so Promote can tag builds `ude-passed`. Without it the step only warns.

Then queue a manual run with the defaults. The first run shows whether the test package deploys (see Open risks below).

## Reading the results

| Where | What it tells you |
|---|---|
| Run summary, **Tests** tab | One line per test method, in the test runs *AAXWarehouseTools X++ SysTest (UDE) \**, *Microsoft WHSTests receiving (UDE)* and *Microsoft WHSTests picking and outbound (UDE)* |
| Run log, *Run X++ tests on ...* and *Run Microsoft ... classes on ...* | Each class as it finishes (`ok` or `FAIL`, with the first line of each failure), throttling waits, and the totals |
| Run log, *Wait for the UDE to be ready* | The UDE's application and platform versions |
| *Deploy test package* log | The package deployer's messages; a failed apply is reported here |
| Build pipeline tags | `ude-passed` on each build that passed |
| The UDE, table `AAXXppTestRunClass` | Every class of the last week's runs with its result JSON |

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| *The finance and operations URL is not set* | Set `D365_ENVIRONMENT_URL` in `AAXWarehouseTools-Test-Auth`, or pass `environmentUrl`. |
| *Wait for the UDE* fails with HTTP 401 or 403 | The test app isn't registered in the UDE's finance and operations app (setup step 3). |
| *Validate service connection* fails | The `nclouse-dev2` connection's secret is wrong or expired, or its app isn't an application user in the UDE (setup step 2). |
| *Deploy test package* fails on a missing module such as `TestEssentials` or `AtlApplicationSuite` | The UDE doesn't carry Microsoft's test modules that the test package references. Report it; the test package can't be deployed there as it is. |
| *Check the test package* finds no package | The build ran before the `test-package` artifact existed. Run the pipeline manually on a newer build. |
| *Another run deployed to nclouse-dev2* | Another run's deploy took the UDE after this run's deploy (for example before a rerun of failed jobs). Not a test failure: start a new run. |
| *Negative control ... did not report 1 passed and 2 failed* | The runner can't be trusted on this UDE; read the control's messages in the log. |
| *The batch job ... did not start within 20 min* | The UDE's batch service isn't running or is busy. |
| Many calls throttled (HTTP 429), classes reported as failed | The UDE throttled the run past its budget. Look for real failures in the classes that reported, then rerun. |
| *The run could not be queued: Class WHS... does not exist on this environment* | The environment doesn't carry Microsoft's `WHSTests` package: a unified developer environment (UDE) does, a unified sandbox (USE) doesn't. Run with `standardWhsTests` off, which never promotes. |
| A Microsoft class fails | Run the same entry locally with SysTestConsole (`/test:Class[Configuration]`, for names up to 81 characters) to tell whether our extension or the environment causes it. Until it's fixed or dropped from the list, it blocks UAT. |
| Catch-weight tests fail with "cannot be reserved because only 0.00 are available" or "cannot be picked because only 0 is/are available" | A known intermittent failure in Microsoft's catch-weight tests (see *Catch-weight tests* above). If no other test failed, rerun the failed jobs. |
| A class failed with demo data errors | The tests assume Contoso demo data (companies, warehouses, items). Compare with a local run of the class. |
| The pipeline isn't triggered by a build | The build pipeline was renamed and no longer matches `source:` in `pipeline/ude-tests.yml`, or the build wasn't on `main`. |

## Open risks

- **Test modules on the UDE.** The test package references Microsoft's test modules (`TestEssentials`, the `Atl*` acceptance test library, `DemoDataWellKnownValues` and others). The build packages contain them, so the build compiles; whether a UDE accepts a package that depends on them is only known from the first deploy.
- **Demo data.** The tests run in the UDE's USMF company; setup they assume beyond its Contoso demo data fails there first, and changes people make to USMF on the UDE can affect them.
- **Run time.** Our suite runs in one job with a 330-minute limit, after a deploy of up to 4 hours. Microsoft's classes add two more jobs, about 3 to 4 hours together (91 seconds a class on a development VM), and the UDE stays locked throughout.
- **Microsoft's classes on the UDE.** A UDE carries the `WHSTests` package; a unified sandbox doesn't, so the jobs need a UDE. They were written for Microsoft's own test environments, and the 19 form classes have never run from a batch job.
- **Catch-weight tests.** They fail intermittently for a cause not yet found (see *Catch-weight tests*), and a failure blocks UAT. If they keep failing on the UDE, comment the classes out of the lists; the lists have no way yet to run a test without letting it block.
