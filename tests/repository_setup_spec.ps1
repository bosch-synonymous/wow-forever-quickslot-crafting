#Requires -Version 7.0
<##
Original, dependency-free contract tests. Git operates only in generated scratch
fixtures; authentication and every GitHub request are replaced inside the module.
No repository creation, publication, commit or push reaches an external service.
##>
[CmdletBinding()]
param(
    [string]$ModulePath = (Join-Path $PSScriptRoot '../tools/GitHubRepository.psm1'),
    [string]$ArtifactsPath = (Join-Path $PSScriptRoot '../scratch/repository-setup-tests')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:CaseResults = [System.Collections.Generic.List[object]]::new()
$script:TestModule = $null
$script:FixtureNumber = 0
$script:LastSetupFailure = $null
$script:TestStates = [System.Collections.Generic.List[object]]::new()
$null = Get-Command git -ErrorAction Stop
$ModulePath = (Resolve-Path -LiteralPath $ModulePath).Path
$runName = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$script:RunRoot = [IO.Path]::GetFullPath((Join-Path $ArtifactsPath $runName))
$null = New-Item -ItemType Directory -Path $script:RunRoot -Force
$script:FixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('wow-addon-bootstrap/scratch/' + $runName)
$null = New-Item -ItemType Directory -Path $script:FixtureRoot -Force

function Assert-True {
    param([bool]$Condition, [string]$Message = 'Expected condition to be true.')
    if (-not $Condition) { throw $Message }
}

function Assert-Equal {
    param($Actual, $Expected, [string]$Message = 'Unexpected value.')
    if ($Actual -cne $Expected) { throw "$Message Expected '$Expected', got '$Actual'." }
}

function Invoke-FixtureGit {
    param([string]$Path, [string[]]$Arguments, [switch]$AllowFailure)
    $raw = @(& git -C $Path @Arguments 2>&1)
    $code = $LASTEXITCODE
    $text = ($raw | ForEach-Object { $_.ToString() }) -join "`n"
    if ($code -ne 0 -and -not $AllowFailure) { throw "Fixture Git command failed ($code): $text" }
    return [pscustomobject]@{ ExitCode = $code; Text = $text }
}

function New-Fixture {
    param([string]$Name = 'sample-addon', [switch]$Initialize, [switch]$Commit)
    $script:FixtureNumber++
    $parent = Join-Path $script:FixtureRoot ('case-' + $script:FixtureNumber)
    $path = Join-Path $parent $Name
    $null = New-Item -ItemType Directory -Path $path -Force
    [IO.File]::WriteAllText((Join-Path $path 'source.lua'), "-- Original uncommitted addon source.`n")
    if ($Initialize -or $Commit) {
        $null = Invoke-FixtureGit $path @('init', '--initial-branch=feature/kept')
    }
    if ($Commit) {
        $null = Invoke-FixtureGit $path @('config', '--local', 'user.name', 'Repository Setup Test')
        $null = Invoke-FixtureGit $path @('config', '--local', 'user.email', 'repository-test@example.invalid')
        $null = Invoke-FixtureGit $path @('add', '--', 'source.lua')
        $null = Invoke-FixtureGit $path @('commit', '-m', 'Existing fixture history')
        [IO.File]::WriteAllText((Join-Path $path 'draft.lua'), "-- Preserve this untracked draft.`n")
    }
    return $path
}

function New-TestModule {
    param([string]$Path, [string]$Name, [string]$Visibility = 'Private')
    if ($script:TestModule) { Remove-Module -ModuleInfo $script:TestModule -Force }
    $script:TestModule = Import-Module -Name $ModulePath -Force -PassThru
    if (-not $Name) { $Name = 'wow-forever-' + (Split-Path -Leaf $Path) }
    $state = [pscustomobject]@{
        Owner = 'bosch-synonymous'; Name = $Name; Visibility = $Visibility
        Token = 'REPOSITORY_SETUP_TOKEN_CANARY_NOT_A_CREDENTIAL'
        CredentialCalls = 0; CredentialError = $false
        Requests = [System.Collections.Generic.List[object]]::new()
        GitCommands = [System.Collections.Generic.List[object]]::new(); ForbiddenGitCommands = 0
        AccountStatus = 200; AccountLogin = 'bosch-synonymous'
        RepoStatus = 404; RepoBody = $null; PostStatus = 201; PostBody = $null
        TransportPath = $null; TransportMessage = 'Mock GitHub transport failed.'; SensitiveErrorBody = $false
    }
    & $script:TestModule {
        param($State)
        $script:RepositorySetupTestState = $State
        $script:RepositorySetupOriginalGitCommand = (Get-Command Invoke-GitCommand -CommandType Function).ScriptBlock
        function script:Invoke-GitCommand {
            param([string]$Path, [string[]]$Arguments)
            $state = $script:RepositorySetupTestState
            $state.GitCommands.Add(@($Arguments))
            $allowed = $Arguments.Count -gt 0 -and $Arguments[0] -in @('rev-parse', 'init', 'remote')
            if ($allowed -and $Arguments[0] -eq 'remote' -and $Arguments.Count -gt 1) {
                $allowed = $Arguments[1] -in @('get-url', 'add')
            }
            if (-not $allowed) {
                $state.ForbiddenGitCommands++
                throw 'Test guard rejected an unexpected or publishing Git command.'
            }
            & $script:RepositorySetupOriginalGitCommand -Path $Path -Arguments $Arguments
        }
        function script:Get-GitHubCredential {
            param([string]$Owner)
            $state = $script:RepositorySetupTestState
            $state.CredentialCalls++
            if ($state.CredentialError) { throw "Mock credential lookup failed: $($state.Token)" }
            if ($Owner -cne $state.Owner) { throw 'Unexpected owner passed to credential lookup.' }
            return $state.Token
        }
        function script:Invoke-GitHubRequest {
            param([string]$Method, [string]$Uri, [string]$Token, $Body)
            $state = $script:RepositorySetupTestState
            if ($Token -cne $state.Token) { throw 'Unexpected credential passed to request.' }
            $route = ([uri]$Uri).AbsolutePath
            $state.Requests.Add([pscustomobject]@{ Method = $Method; Uri = $Uri; Route = $route; Body = $Body })
            if ($route -eq $state.TransportPath) { throw $state.TransportMessage }
            $metadata = [pscustomobject]@{
                name = $state.Name; owner = [pscustomobject]@{ login = $state.Owner }
                private = ($state.Visibility -eq 'Private'); visibility = $state.Visibility.ToLowerInvariant()
                html_url = "https://github.com/$($state.Owner)/$($state.Name)"
                clone_url = "https://github.com/$($state.Owner)/$($state.Name).git"
            }
            if ($Method -eq 'GET' -and $route -eq '/user') {
                return [pscustomobject]@{ StatusCode = $state.AccountStatus; Body = [pscustomobject]@{ login = $state.AccountLogin } }
            }
            if ($Method -eq 'GET' -and $route -eq "/repos/$($state.Owner)/$($state.Name)") {
                $responseBody = if ($null -ne $state.RepoBody) { $state.RepoBody } else { $metadata }
                if ($state.SensitiveErrorBody) { $responseBody = [pscustomobject]@{ message = $state.Token } }
                return [pscustomobject]@{ StatusCode = $state.RepoStatus; Body = $responseBody }
            }
            if ($Method -eq 'POST' -and $route -eq '/user/repos') {
                $responseBody = if ($null -ne $state.PostBody) { $state.PostBody } else { $metadata }
                return [pscustomobject]@{ StatusCode = $state.PostStatus; Body = $responseBody }
            }
            throw "Unexpected mocked GitHub route: $Method $route"
        }
    } $state
    $script:TestStates.Add($state)
    return $state
}

function Invoke-Setup {
    param([string]$Path, [hashtable]$Options = @{})
    $parameters = @{ Path = $Path; Owner = 'bosch-synonymous'; Confirm = $false; ErrorAction = 'Stop' }
    foreach ($key in $Options.Keys) { $parameters[$key] = $Options[$key] }
    Initialize-GitHubRepository @parameters
}

function Assert-SetupFails {
    param([string]$Path, [hashtable]$Options = @{})
    $failed = $false; $script:LastSetupFailure = $null
    try { $null = Invoke-Setup $Path $Options }
    catch { $failed = $true; $script:LastSetupFailure = $_.Exception.Message }
    Assert-True $failed 'Setup unexpectedly succeeded.'
}

function Assert-NoPosts {
    param($State)
    Assert-Equal @($State.Requests | Where-Object Method -eq 'POST').Count 0 'An unsafe create request was sent.'
}

function Assert-NoLocalRepository {
    param([string]$Path)
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $Path '.git'))) 'Setup unexpectedly initialized Git.'
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $Path 'source.lua'))) "-- Original uncommitted addon source.`n" 'Source changed.'
}

function Test-Case {
    param([string]$Name, [scriptblock]$Run)
    try {
        $firstState = $script:TestStates.Count
        & $Run
        for ($index = $firstState; $index -lt $script:TestStates.Count; $index++) {
            Assert-Equal $script:TestStates[$index].ForbiddenGitCommands 0 'Setup attempted a forbidden Git command.'
        }
        $script:CaseResults.Add([pscustomobject]@{ Name = $Name; Passed = $true })
        Write-Host "PASS $Name"
    }
    catch {
        $script:CaseResults.Add([pscustomobject]@{ Name = $Name; Passed = $false; Error = $_.Exception.Message })
        Write-Host "FAIL $Name`: $($_.Exception.Message)"
    }
}

$savedEnvironment = @{}
foreach ($name in @('GIT_CEILING_DIRECTORIES', 'GIT_CONFIG_GLOBAL', 'GIT_CONFIG_NOSYSTEM')) {
    $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
    # These process-only values keep plain scratch fixtures outside the enclosing
    # checkout and avoid personal hooks/signing/configuration in synthetic commits.
    [Environment]::SetEnvironmentVariable('GIT_CEILING_DIRECTORIES', $script:FixtureRoot, 'Process')
    [Environment]::SetEnvironmentVariable('GIT_CONFIG_GLOBAL', (Join-Path $script:RunRoot 'empty-gitconfig'), 'Process')
    [Environment]::SetEnvironmentVariable('GIT_CONFIG_NOSYSTEM', '1', 'Process')

    Test-Case 'WhatIf is offline and leaves source, Git state and credentials untouched' {
        $path = New-Fixture
        $state = New-TestModule $path
        $plan = Invoke-Setup $path @{ WhatIf = $true }
        Assert-NoLocalRepository $path
        Assert-Equal $state.CredentialCalls 0
        Assert-Equal $state.Requests.Count 0
        Assert-Equal @(Get-ChildItem -LiteralPath $path -Recurse -Force).Count 1 'WhatIf wrote to the target folder.'
        Assert-Equal $plan.WhatIf $true
        Assert-Equal $plan.Completed $false
        Assert-Equal $plan.Name 'wow-forever-sample-addon'
        Assert-Equal $plan.Visibility 'Private'
    }

    Test-Case 'new setup creates a private GitHub repository and local origin without publishing source' {
        $path = New-Fixture
        $state = New-TestModule $path
        $result = Invoke-Setup $path
        Assert-Equal $state.CredentialCalls 1
        $posts = @($state.Requests | Where-Object Method -eq 'POST')
        Assert-Equal $posts.Count 1
        Assert-Equal $posts[0].Body.name 'wow-forever-sample-addon'
        Assert-Equal $posts[0].Body.private $true
        Assert-Equal $posts[0].Body.auto_init $false 'The remote must remain empty.'
        Assert-Equal $result.Completed $true
        Assert-Equal (Invoke-FixtureGit $path @('remote', 'get-url', 'origin')).Text 'https://github.com/bosch-synonymous/wow-forever-sample-addon.git'
        Assert-Equal (Invoke-FixtureGit $path @('ls-files')).Text '' 'Setup staged source.'
        Assert-True ((Invoke-FixtureGit $path @('rev-parse', '--verify', 'HEAD') -AllowFailure).ExitCode -ne 0) 'Setup created a commit.'
        Assert-True ((Invoke-FixtureGit $path @('status', '--porcelain')).Text -match '\?\? source\.lua') 'Source is no longer untracked.'
        Assert-Equal @($state.Requests | Where-Object { $_.Method -notin @('GET', 'POST') }).Count 0
    }

    Test-Case 'a second setup reuses existing state without another create request' {
        $path = New-Fixture
        $state = New-TestModule $path
        $null = Invoke-Setup $path
        $origin = (Invoke-FixtureGit $path @('remote', 'get-url', 'origin')).Text
        $state.RepoStatus = 200; $state.Requests.Clear()
        $result = Invoke-Setup $path
        Assert-NoPosts $state
        Assert-Equal $result.Completed $true
        Assert-Equal (Invoke-FixtureGit $path @('remote', 'get-url', 'origin')).Text $origin
        Assert-Equal (Invoke-FixtureGit $path @('ls-files')).Text ''
        Assert-True ((Invoke-FixtureGit $path @('rev-parse', '--verify', 'HEAD') -AllowFailure).ExitCode -ne 0)
    }

    Test-Case 'existing branch, history, tracked source and untracked draft survive setup' {
        $path = New-Fixture -Commit
        $head = (Invoke-FixtureGit $path @('rev-parse', 'HEAD')).Text
        $status = (Invoke-FixtureGit $path @('status', '--porcelain')).Text
        $state = New-TestModule $path; $state.RepoStatus = 200
        $null = Invoke-Setup $path
        Assert-NoPosts $state
        Assert-Equal (Invoke-FixtureGit $path @('branch', '--show-current')).Text 'feature/kept'
        Assert-Equal (Invoke-FixtureGit $path @('rev-parse', 'HEAD')).Text $head
        Assert-Equal (Invoke-FixtureGit $path @('status', '--porcelain')).Text $status
        Assert-Equal (Invoke-FixtureGit $path @('rev-list', '--count', 'HEAD')).Text '1'
    }

    Test-Case 'ancestor repositories are rejected before credential lookup or network use' {
        $ancestor = New-Fixture -Initialize
        $nested = Join-Path $ancestor 'nested-addon'; $null = New-Item -ItemType Directory -Path $nested
        [IO.File]::WriteAllText((Join-Path $nested 'source.lua'), "-- Original uncommitted addon source.`n")
        $state = New-TestModule $nested
        Assert-SetupFails $nested
        Assert-Equal $state.CredentialCalls 0; Assert-Equal $state.Requests.Count 0
        Assert-NoLocalRepository $nested
        Assert-Equal (Invoke-FixtureGit $ancestor @('remote')).Text ''
    }

    Test-Case 'foreign origins are rejected before authentication and remain unchanged' {
        $path = New-Fixture -Initialize
        $foreign = 'https://github.com/someone-else/unrelated.git'
        $null = Invoke-FixtureGit $path @('remote', 'add', 'origin', $foreign)
        $state = New-TestModule $path
        Assert-SetupFails $path
        Assert-Equal $state.CredentialCalls 0; Assert-Equal $state.Requests.Count 0
        Assert-Equal (Invoke-FixtureGit $path @('remote', 'get-url', 'origin')).Text $foreign
    }

    Test-Case 'the authenticated account must match the requested owner before any mutation' {
        $path = New-Fixture; $state = New-TestModule $path
        $state.AccountLogin = 'different-account'
        Assert-SetupFails $path
        Assert-NoPosts $state; Assert-NoLocalRepository $path
        Assert-Equal $state.Requests.Count 1
    }

    Test-Case 'account HTTP failures cannot be mistaken for an absent target repository' {
        foreach ($status in @(401, 403)) {
            $path = New-Fixture; $state = New-TestModule $path; $state.AccountStatus = $status
            Assert-SetupFails $path
            Assert-NoPosts $state; Assert-NoLocalRepository $path
            Assert-Equal $state.CredentialCalls 1; Assert-Equal $state.Requests.Count 1
        }
    }

    Test-Case 'only repository 404 allows creation; authorization and service failures do not' {
        foreach ($status in @(401, 403, 429, 500)) {
            $path = New-Fixture; $state = New-TestModule $path; $state.RepoStatus = $status
            Assert-SetupFails $path
            Assert-NoPosts $state; Assert-NoLocalRepository $path
            Assert-Equal $state.CredentialCalls 1; Assert-Equal $state.Requests.Count 2
        }
    }

    Test-Case 'transport or credential failures leave both local Git and remote creation untouched' {
        $path = New-Fixture; $state = New-TestModule $path
        $state.TransportPath = "/repos/$($state.Owner)/$($state.Name)"
        Assert-SetupFails $path; Assert-NoPosts $state; Assert-NoLocalRepository $path
        Assert-Equal $state.CredentialCalls 1; Assert-Equal $state.Requests.Count 2
        $path = New-Fixture; $state = New-TestModule $path; $state.CredentialError = $true
        Assert-SetupFails $path; Assert-Equal $state.Requests.Count 0; Assert-NoLocalRepository $path
        Assert-Equal $state.CredentialCalls 1
    }

    Test-Case 'POST must return created status before local initialization or origin changes' {
        foreach ($status in @(200, 401, 403, 422, 500)) {
            $path = New-Fixture; $state = New-TestModule $path; $state.PostStatus = $status
            Assert-SetupFails $path; Assert-NoLocalRepository $path
            Assert-Equal @($state.Requests | Where-Object Method -eq 'POST').Count 1
        }
    }

    Test-Case 'created repository metadata must match owner, name and private visibility' {
        foreach ($invalid in @('owner', 'name', 'privacy', 'visibility')) {
            $path = New-Fixture; $state = New-TestModule $path
            $body = [pscustomobject]@{ name = $state.Name; owner = [pscustomobject]@{ login = $state.Owner }; private = $true; visibility = 'private' }
            if ($invalid -eq 'owner') { $body.owner.login = 'different-account' }
            elseif ($invalid -eq 'name') { $body.name = 'different-repository' }
            elseif ($invalid -eq 'privacy') { $body.private = $false }
            else { $body.visibility = 'public' }
            $state.PostBody = $body
            Assert-SetupFails $path; Assert-NoLocalRepository $path
            Assert-Equal @($state.Requests | Where-Object Method -eq 'POST').Count 1
        }
    }

    Test-Case 'an existing matching repository is reused while a visibility mismatch is preserved and rejected' {
        $path = New-Fixture; $state = New-TestModule $path; $state.RepoStatus = 200
        $null = Invoke-Setup $path; Assert-NoPosts $state
        $path = New-Fixture; $state = New-TestModule $path; $state.RepoStatus = 200
        $state.RepoBody = [pscustomobject]@{ name = $state.Name; owner = [pscustomobject]@{ login = $state.Owner }; private = $false; visibility = 'public' }
        Assert-SetupFails $path; Assert-NoPosts $state; Assert-NoLocalRepository $path
        Assert-Equal $state.Requests.Count 2
    }

    Test-Case 'an explicit repository name and public visibility are passed without changing the default policy' {
        $path = New-Fixture; $state = New-TestModule $path -Name 'wow-forever-custom-addon' -Visibility 'Public'
        $result = Invoke-Setup $path @{ Name = 'wow-forever-custom-addon'; Visibility = 'Public' }
        $post = @($state.Requests | Where-Object Method -eq 'POST')[0]
        Assert-Equal $post.Body.name 'wow-forever-custom-addon'; Assert-Equal $post.Body.private $false
        Assert-Equal $result.Visibility 'Public'
        Assert-Equal (Invoke-FixtureGit $path @('remote', 'get-url', 'origin')).Text 'https://github.com/bosch-synonymous/wow-forever-custom-addon.git'
    }

    Test-Case 'credential canaries never appear in normal output or HTTP error diagnostics' {
        $path = New-Fixture; $state = New-TestModule $path
        $captured = (& { Invoke-Setup $path } *>&1 | Out-String)
        Assert-True (-not $captured.Contains($state.Token)) 'A credential canary escaped through normal output.'
        $path = New-Fixture; $state = New-TestModule $path
        $state.RepoStatus = 403; $state.SensitiveErrorBody = $true
        $captured = (& { try { Invoke-Setup $path } catch { $_ | Out-String } } *>&1 | Out-String)
        Assert-True (-not $captured.Contains($state.Token)) 'A credential canary escaped through an error diagnostic.'
        Assert-NoPosts $state; Assert-NoLocalRepository $path
        foreach ($routeKind in @('account', 'repository', 'credential')) {
            $path = New-Fixture; $state = New-TestModule $path
            if ($routeKind -eq 'credential') { $state.CredentialError = $true }
            else {
                $state.TransportPath = if ($routeKind -eq 'account') { '/user' } else { "/repos/$($state.Owner)/$($state.Name)" }
                $state.TransportMessage = "Mock transport included a credential canary: $($state.Token)"
            }
            $captured = (& { try { Invoke-Setup $path } catch { $_ | Out-String } } *>&1 | Out-String)
            Assert-True (-not $captured.Contains($state.Token)) 'A credential canary escaped through a transport or credential diagnostic.'
            Assert-NoPosts $state; Assert-NoLocalRepository $path
            Assert-Equal $state.CredentialCalls 1
        }
    }
}
finally {
    foreach ($name in $savedEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
    }
    if ($script:TestModule) { Remove-Module -ModuleInfo $script:TestModule -Force }
}

$failures = @($script:CaseResults | Where-Object { -not $_.Passed })
$receipt = [ordered]@{
    CheckedAtUtc = [DateTime]::UtcNow.ToString('o')
    PowerShell = $PSVersionTable.PSVersion.ToString()
    Module = $ModulePath
    ModuleSha256 = (Get-FileHash -LiteralPath $ModulePath -Algorithm SHA256).Hash
    Tests = $script:CaseResults.Count
    Failures = $failures.Count
    ExternalRequests = 0
    ArtifactRoot = $script:RunRoot
    FixtureRoot = $script:FixtureRoot
    Cases = @($script:CaseResults)
    Limitations = 'Mocked GitHub/credential contracts and real disposable local Git only; no live GitHub permissions or service behavior verified.'
}
$receiptPath = Join-Path $script:RunRoot 'receipt.json'
$receipt | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $receiptPath -Encoding utf8
Write-Host "$($script:CaseResults.Count) repository setup cases; $($failures.Count) failures. Receipt: $receiptPath"
if ($failures.Count) { throw "$($failures.Count) repository setup cases failed." }
