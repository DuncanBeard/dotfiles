BeforeAll {
  $repositoryRoot = Split-Path -Parent $PSScriptRoot
  $templatePath = Join-Path $repositoryRoot 'run_before_windows-logseq.ps1.tmpl'

  function Get-RenderedScript {
    param([hashtable]$Data)
    $overridePath = Join-Path $TestDrive 'logseq-data.json'
    $Data | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $overridePath
    $output = & chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $templatePath
    if ($LASTEXITCODE -ne 0) {
      throw 'Unable to render the Logseq script.'
    }
    $output -join "`n"
  }

  $logseqData = & chezmoi --source $repositoryRoot execute-template '{{ .packages.windows.logseq | toJson }}'
  if ($LASTEXITCODE -ne 0) {
    throw 'Unable to render the Logseq package data.'
  }
  $logseq = ($logseqData -join "`n") | ConvertFrom-Json
  $expectedUrl = "https://github.com/logseq/og/releases/download/$($logseq.version)/Logseq-OG-win-x64-$($logseq.version).zip"

  # Stands in for the release zip. The script is rendered with the fixture's
  # SHA256 pinned in place of the release's.
  $fixtureSource = Join-Path $TestDrive 'fixture'
  New-Item -ItemType Directory -Path (Join-Path $fixtureSource 'resources\app') -Force | Out-Null
  Set-Content -LiteralPath (Join-Path $fixtureSource 'Logseq-OG.exe') -Value 'not really Logseq'
  Set-Content -LiteralPath (Join-Path $fixtureSource 'resources\app\package.json') -Value '{}'
  $fixtureZip = Join-Path $TestDrive 'fixture.zip'
  Compress-Archive -Path (Join-Path $fixtureSource '*') -DestinationPath $fixtureZip
  $fixtureSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $fixtureZip).Hash.ToLowerInvariant()

  $logseqScriptText = Get-RenderedScript @{
    email = 'user@example.com'
    optionalApps = $true
    packages = @{ windows = @{ logseq = @{ sha256 = $fixtureSha256 } } }
  }
  $logseqScript = [scriptblock]::Create($logseqScriptText)

  function winget { throw 'WinGet must be mocked during tests.' }

  function Get-LogseqWarning {
    param($Output)
    @($Output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object Message)
  }
}

Describe 'Windows Logseq install' {
  BeforeEach {
    $script:originalEnv = @{ LOCALAPPDATA = $env:LOCALAPPDATA; APPDATA = $env:APPDATA; TMP = $env:TMP }
    $script:originalExitCode = $global:LASTEXITCODE
    $root = Join-Path $TestDrive ([guid]::NewGuid())
    $env:LOCALAPPDATA = Join-Path $root 'Local'
    $env:APPDATA = Join-Path $root 'Roaming'
    $env:TMP = Join-Path $root 'Temp'
    New-Item -ItemType Directory -Path $env:LOCALAPPDATA, $env:APPDATA, $env:TMP -Force | Out-Null

    $script:installDir = Join-Path $env:LOCALAPPDATA 'Programs\LogseqPortable'
    $script:shortcutPath = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Logseq.lnk'
    $script:wingetInstalled = $false
    $script:wingetListExitCode = $null
    $script:elevatedExitCode = 0
    $script:corruptDownload = $false
    $script:operations = [System.Collections.Generic.List[string]]::new()
    $script:elevatedCalls = [System.Collections.Generic.List[object]]::new()
    $script:downloads = [System.Collections.Generic.List[string]]::new()

    Mock winget {
      if ($args[0] -ne 'list') { throw "Unexpected winget $($args[0])" }
      $global:LASTEXITCODE = if ($null -ne $script:wingetListExitCode) { $script:wingetListExitCode }
        elseif ($script:wingetInstalled) { 0 } else { -1978335212 }
    }
    Mock Start-Process {
      $script:elevatedCalls.Add([pscustomobject]@{ FilePath = $FilePath; Verb = $Verb; Arguments = @($ArgumentList) })
      $script:operations.Add('uninstall')
      [pscustomobject]@{ ExitCode = $script:elevatedExitCode }
    }
    Mock Invoke-WebRequest {
      $script:downloads.Add($Uri)
      $script:operations.Add('download')
      if ($script:corruptDownload) {
        Set-Content -LiteralPath $OutFile -Value 'not the release'
      } else {
        Copy-Item -LiteralPath $fixtureZip -Destination $OutFile
      }
    }
  }

  AfterEach {
    foreach ($name in $script:originalEnv.Keys) {
      Set-Item -Path "env:$name" -Value $script:originalEnv[$name]
    }
    $global:LASTEXITCODE = $script:originalExitCode
  }

  It 'unpacks the release zip and adds a Start menu shortcut' {
    & $logseqScript

    @($script:downloads) | Should -Be @($expectedUrl)
    Join-Path $script:installDir 'Logseq-OG.exe' | Should -Exist
    Join-Path $script:installDir 'resources\app\package.json' | Should -Exist
    (Get-Content -LiteralPath (Join-Path $script:installDir '.chezmoi-sha256') -Raw).Trim() | Should -Be $fixtureSha256
    "$script:installDir.new" | Should -Not -Exist
    @(Get-ChildItem -LiteralPath $env:TMP) | Should -BeNullOrEmpty
    $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($script:shortcutPath)
    $shortcut.TargetPath | Should -Be (Join-Path $script:installDir 'Logseq-OG.exe')
    $shortcut.WorkingDirectory | Should -Be $script:installDir
    $script:elevatedCalls.Count | Should -Be 0
  }

  It 'does not download again when the pinned release is installed, but restores the shortcut' {
    & $logseqScript
    Remove-Item -LiteralPath $script:shortcutPath

    & $logseqScript

    $script:downloads.Count | Should -Be 1
    $script:shortcutPath | Should -Exist
  }

  It 'replaces an install of another release and points the shortcut at it' {
    New-Item -ItemType Directory -Path $script:installDir -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $script:installDir '.chezmoi-sha256') -Value 'another-release'
    Set-Content -LiteralPath (Join-Path $script:installDir 'stale.dll') -Value 'old'
    $oldExe = Join-Path $script:installDir 'Logseq.exe'
    Set-Content -LiteralPath $oldExe -Value 'Logseq 0.10.x'
    New-Item -ItemType Directory -Path (Split-Path -Parent $script:shortcutPath) -Force | Out-Null
    $oldShortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($script:shortcutPath)
    $oldShortcut.TargetPath = $oldExe
    $oldShortcut.Save()

    & $logseqScript

    $script:downloads.Count | Should -Be 1
    Join-Path $script:installDir 'stale.dll' | Should -Not -Exist
    Join-Path $script:installDir 'Logseq-OG.exe' | Should -Exist
    "$script:installDir.old" | Should -Not -Exist
    (New-Object -ComObject WScript.Shell).CreateShortcut($script:shortcutPath).TargetPath |
      Should -Be (Join-Path $script:installDir 'Logseq-OG.exe')
  }

  It 'keeps the old install and asks to close Logseq when it is in use' {
    New-Item -ItemType Directory -Path $script:installDir -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $script:installDir '.chezmoi-sha256') -Value 'another-release'
    $inUse = Join-Path $script:installDir 'Logseq.exe'
    Set-Content -LiteralPath $inUse -Value 'running'
    $handle = [IO.File]::Open($inUse, 'Open', 'Read', 'Read')
    try {
      $output = & $logseqScript 3>&1
    } finally {
      $handle.Dispose()
    }

    (Get-LogseqWarning $output) | Should -BeLike '*Close Logseq*chezmoi apply carries on*'
    Get-Content -LiteralPath $inUse | Should -Be 'running'
  }

  It 'refuses a download whose SHA256 does not match, and deletes it' {
    $script:corruptDownload = $true

    $output = & $logseqScript 3>&1

    (Get-LogseqWarning $output) | Should -BeLike "*has SHA256 *, expected $fixtureSha256*"
    $script:installDir | Should -Not -Exist
    $script:shortcutPath | Should -Not -Exist
    @(Get-ChildItem -LiteralPath $env:TMP) | Should -BeNullOrEmpty
  }

  It 'uninstalls a winget Logseq, elevated, before unpacking' {
    $script:wingetInstalled = $true

    & $logseqScript

    $script:elevatedCalls.Count | Should -Be 1
    $call = $script:elevatedCalls[0]
    $call.FilePath | Should -Be 'winget'
    $call.Verb | Should -Be 'RunAs'
    $call.Arguments[0] | Should -Be 'uninstall'
    $call.Arguments[$call.Arguments.IndexOf('--id') + 1] | Should -Be $logseq.wingetId
    $call.Arguments | Should -Contain '--exact'
    $call.Arguments | Should -Contain '--all-versions'
    @($script:operations) | Should -Be @('uninstall', 'download')
  }

  It 'warns and does not unpack when the winget uninstall fails' {
    $script:wingetInstalled = $true
    $script:elevatedExitCode = 5

    $output = & $logseqScript 3>&1

    (Get-LogseqWarning $output) | Should -BeLike "*uninstall $($logseq.wingetId)*exit code 5*"
    $script:downloads.Count | Should -Be 0
  }

  It 'warns and does not unpack when the UAC prompt for the uninstall is cancelled' {
    $script:wingetInstalled = $true
    Mock Start-Process { throw 'The operation was canceled by the user.' }

    $output = & $logseqScript 3>&1

    (Get-LogseqWarning $output) | Should -BeLike '*canceled by the user*'
    $script:downloads.Count | Should -Be 0
  }

  It 'warns when winget cannot list installed packages' {
    $script:wingetListExitCode = 7

    $output = & $logseqScript 3>&1

    (Get-LogseqWarning $output) | Should -BeLike "*list $($logseq.wingetId)*exit code 7*"
    $script:downloads.Count | Should -Be 0
  }

  It 'warns about nothing when Logseq is set up' {
    $output = & $logseqScript 3>&1

    Get-LogseqWarning $output | Should -BeNullOrEmpty
  }
}

Describe 'Windows Logseq under Windows PowerShell' {
  # chezmoi runs .ps1 scripts with Windows PowerShell. Started from pwsh, it
  # passes on pwsh's PSModulePath, which puts PowerShell 7's modules first.
  It 'installs with PowerShell 7 modules on PSModulePath' {
    $root = Join-Path $TestDrive 'winps'
    $local = Join-Path $root 'Local'
    $temp = Join-Path $root 'Temp'
    New-Item -ItemType Directory -Path $local, (Join-Path $root 'Roaming'), $temp -Force | Out-Null
    $stubs = @'
function winget { $global:LASTEXITCODE = -1978335212 }
function Invoke-WebRequest { param($Uri, $OutFile, [switch]$UseBasicParsing) Copy-Item -LiteralPath $env:LOGSEQ_TEST_ZIP -Destination $OutFile }
'@
    $scriptPath = Join-Path $root 'windows-logseq.ps1'
    Set-Content -LiteralPath $scriptPath -Value ($stubs + "`n" + $logseqScriptText)

    $start = [Diagnostics.ProcessStartInfo]::new('powershell.exe', "-NoLogo -NoProfile -File `"$scriptPath`"")
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.Environment['PSModulePath'] = (& pwsh -NoLogo -NoProfile -Command '$env:PSModulePath')
    $start.Environment['LOCALAPPDATA'] = $local
    $start.Environment['APPDATA'] = Join-Path $root 'Roaming'
    $start.Environment['TMP'] = $temp
    $start.Environment['TEMP'] = $temp
    $start.Environment['LOGSEQ_TEST_ZIP'] = $fixtureZip
    $process = [Diagnostics.Process]::Start($start)
    $stderr = $process.StandardError.ReadToEndAsync()
    $output = $process.StandardOutput.ReadToEnd() + $stderr.Result
    $process.WaitForExit()

    $output | Should -Not -Match 'WARNING'
    Join-Path $local 'Programs\LogseqPortable\Logseq-OG.exe' | Should -Exist
  }
}

Describe 'Windows Logseq gates' {
  It 'renders nothing when <Case>' -ForEach @(
    @{ Case = 'optionalApps is false'; Data = @{ email = 'user@example.com'; optionalApps = $false } }
    @{ Case = 'on linux'; Data = @{ email = 'user@example.com'; chezmoi = @{ os = 'linux' } } }
    @{ Case = 'on darwin'; Data = @{ email = 'user@example.com'; chezmoi = @{ os = 'darwin' } } }
  ) {
    (Get-RenderedScript $Data).Trim() | Should -BeNullOrEmpty
  }

  It 'installs Logseq when optionalApps has not been set' {
    $overridePath = Join-Path $TestDrive 'no-gate.json'
    @{ email = 'user@example.com' } | ConvertTo-Json | Set-Content -LiteralPath $overridePath
    $configPath = Join-Path $TestDrive 'empty.toml'
    Set-Content -LiteralPath $configPath -Value ''
    $output = & chezmoi --source $repositoryRoot --config $configPath --override-data-file $overridePath execute-template --file $templatePath
    $LASTEXITCODE | Should -Be 0
    ($output -join "`n") | Should -Match ([regex]::Escape($logseq.sha256))
  }
}
