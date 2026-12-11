BeforeAll {
  $repositoryRoot = Split-Path -Parent $PSScriptRoot
  $templatePath = Join-Path $repositoryRoot 'run_before_windows-install-packages.ps1.tmpl'
  $bootstrapDataPath = Join-Path $TestDrive 'bootstrap-data.json'
  @{ email = 'user@example.com'; optionalApps = $true } | ConvertTo-Json |
    Set-Content -LiteralPath $bootstrapDataPath
  $rendered = & chezmoi --source $repositoryRoot --override-data-file $bootstrapDataPath execute-template --file $templatePath
  if ($LASTEXITCODE -ne 0) {
    throw 'Unable to render the Windows bootstrap.'
  }
  $bootstrap = [scriptblock]::Create(($rendered -join "`n"))

  $packageData = & chezmoi --source $repositoryRoot execute-template '{{ .packages.windows | toJson }}'
  if ($LASTEXITCODE -ne 0) {
    throw 'Unable to render the Windows package data.'
  }
  $windowsPackages = ($packageData -join "`n") | ConvertFrom-Json
  $requiredPackageIds = @($windowsPackages.winget)
  $optionalPackageIds = @($windowsPackages.wingetOptional)
  $nonMicrosoftPackageIds = @($windowsPackages.wingetNonMicrosoft)
  $microsoftPackageIds = @($windowsPackages.wingetMicrosoft)
  $packageIds = @($requiredPackageIds + $optionalPackageIds + $nonMicrosoftPackageIds)
  $sourceSpecs = @($windowsPackages.wingetSources)
  $rexChannels = $windowsPackages.rex.channels
  $rexSource = $windowsPackages.rex.source
  $defaultRexPackageId = $rexChannels.preview
  $installIds = @($packageIds + $defaultRexPackageId)
  $installSources = @(@($packageIds | ForEach-Object { 'winget' }) + $rexSource)
  $fontSpecs = @($windowsPackages.fonts)
  $npmSpecs = @($windowsPackages.npmMicrosoft)
  $nodeDirectory = Join-Path $env:ProgramFiles 'nodejs'

  function New-Bootstrap {
    param([hashtable]$Data)
    $overridePath = Join-Path $TestDrive 'bootstrap-variant.json'
    $Data | ConvertTo-Json | Set-Content -LiteralPath $overridePath
    $output = & chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $templatePath
    if ($LASTEXITCODE -ne 0) {
      throw 'Unable to render the Windows bootstrap.'
    }
    [scriptblock]::Create(($output -join "`n"))
  }

  function Get-RenderedPackageIds {
    param([hashtable]$Data)
    $overridePath = Join-Path $TestDrive 'gate-data.json'
    $Data | ConvertTo-Json | Set-Content -LiteralPath $overridePath
    $output = & chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $templatePath
    if ($LASTEXITCODE -ne 0) {
      throw 'Unable to render the Windows bootstrap.'
    }
    $ast = [System.Management.Automation.Language.Parser]::ParseInput(
      ($output -join "`n"), [ref]$null, [ref]$null
    )
    $assignment = $ast.Find({
      param($node)
      $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -eq '$packageIds'
    }, $true)
    @(& ([scriptblock]::Create($assignment.Right.Extent.Text)))
  }

  function winget { throw 'WinGet must be mocked during tests.' }
  function oh-my-posh { throw 'Oh My Posh must be mocked during tests.' }
  function rex { throw 'Rex must be mocked during tests.' }
  function npm { throw 'npm must be mocked during tests.' }

  # Stands in for the user32 type the script compiles, so nothing is broadcast.
  if (-not ('ChezmoiTest.Broadcast' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
namespace ChezmoiTest {
  public static class Broadcast {
    public static List<string> Calls = new List<string>();
    public static IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult) {
      Calls.Add(hWnd + ":" + Msg + ":" + lParam + ":" + fuFlags + ":" + uTimeout);
      lpdwResult = UIntPtr.Zero;
      return IntPtr.Zero;
    }
  }
}
"@
  }

  function New-PiLeftovers {
    New-Item -ItemType Directory -Path (Join-Path $script:piNodePath 'current'), (Join-Path $script:piInstallPath 'node_modules'), $script:piBinPath -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $script:piNodePath 'current\node.exe') -Value 'node'
    Set-Content -LiteralPath (Join-Path $script:piInstallPath 'node_modules\pi.js') -Value 'pi'
    foreach ($file in 'pi', 'pi.cmd', 'pi.ps1', 'pi-launcher.js', 'fd.exe', 'rg.exe') {
      Set-Content -LiteralPath (Join-Path $script:piBinPath $file) -Value $file
    }
  }

  function pwsh { throw 'PowerShell 7 must be mocked during tests.' }
  $moduleSpecs = @($windowsPackages.psModules)
}

Describe 'Windows prerequisite bootstrap' {
  BeforeEach {
    $script:originalPath = $env:Path
    $script:originalExitCode = $global:LASTEXITCODE
    $script:packageExitCode = 0
    $script:fontExitCode = 0
    $script:registerFonts = $true
    $script:installedFamilies = @($fontSpecs.family)
    $script:packageCalls = [System.Collections.Generic.List[object]]::new()
    $script:sourceCalls = [System.Collections.Generic.List[object]]::new()
    $script:elevatedCalls = [System.Collections.Generic.List[object]]::new()
    $script:registeredSources = @($sourceSpecs.name)
    $script:elevatedExitCode = 0
    $script:fontCalls = [System.Collections.Generic.List[string]]::new()
    $script:operations = [System.Collections.Generic.List[string]]::new()
    $script:installedRexIds = @()
    $script:uninstallCalls = [System.Collections.Generic.List[string]]::new()
    $script:uninstallExitCode = 0
    $script:rexCalls = [System.Collections.Generic.List[object]]::new()
    $script:rexExitCode = 0
    $script:rexRunValue = $false
    $script:runValueRemoved = $false
    $script:nodeInstalled = $true
    $script:npmCommands = @()
    $script:npmCalls = [System.Collections.Generic.List[object]]::new()
    $script:npmFirstPathEntries = [System.Collections.Generic.List[string]]::new()
    $script:npmExitCode = 0
    $script:npmProvidesCommand = $true
    $script:originalEnv = @{ LOCALAPPDATA = $env:LOCALAPPDATA; USERPROFILE = $env:USERPROFILE }
    $root = Join-Path $TestDrive ([guid]::NewGuid())
    $env:LOCALAPPDATA = Join-Path $root 'Local'
    $env:USERPROFILE = Join-Path $root 'Profile'
    New-Item -ItemType Directory -Path $env:LOCALAPPDATA, $env:USERPROFILE -Force | Out-Null
    $script:piNodePath = Join-Path $env:LOCALAPPDATA 'pi-node'
    $script:piInstallPath = Join-Path $env:USERPROFILE '.pi\agent\install'
    $script:piBinPath = Join-Path $env:USERPROFILE '.pi\agent\bin'
    $script:userPath = 'C:\Tools;%USERPROFILE%\bin;C:\Other'
    $script:userPathKind = 'ExpandString'
    $script:registryWrites = [System.Collections.Generic.List[object]]::new()
    $script:processes = @()
    $script:leftoversAtNpm = $null
    $script:pathAtNpm = $null
    [ChezmoiTest.Broadcast]::Calls.Clear()

    Mock Get-Item {
      $key = [pscustomobject]@{}
      $key | Add-Member -MemberType ScriptMethod -Name GetValue -Value { param($name, $default, $options) $script:userPath }
      $key | Add-Member -MemberType ScriptMethod -Name GetValueKind -Value { param($name) [Microsoft.Win32.RegistryValueKind]$script:userPathKind } -PassThru
    } -ParameterFilter { $LiteralPath -eq 'HKCU:\Environment' }
    Mock Set-ItemProperty {
      $script:registryWrites.Add([pscustomobject]@{ Name = $Name; Value = $Value; Type = $Type })
    } -ParameterFilter { $LiteralPath -eq 'HKCU:\Environment' }
    Mock Get-CimInstance { $script:processes } -ParameterFilter { $ClassName -eq 'Win32_Process' }
    Mock Add-Type { [ChezmoiTest.Broadcast] } -ParameterFilter { $Namespace -eq 'Chezmoi' }

    $script:moduleCalls = [System.Collections.Generic.List[object]]::new()
    $script:moduleExitCode = 0

    Mock pwsh {
      $module = $args[$args.IndexOf('-args') + 1]
      $script:moduleCalls.Add(@($args))
      $script:operations.Add("module:$module")
      $global:LASTEXITCODE = $script:moduleExitCode
    }
    Mock npm {
      $script:leftoversAtNpm = @($script:piNodePath, $script:piInstallPath, (Join-Path $script:piBinPath 'pi.cmd')) |
        Where-Object { Test-Path -LiteralPath $_ }
      $script:pathAtNpm = @($env:Path -split ';')
      $script:npmCalls.Add(@($args))
      $script:npmFirstPathEntries.Add(($env:Path -split ';')[0])
      $script:operations.Add("npm:$($args[2])")
      $global:LASTEXITCODE = $script:npmExitCode
      if ($script:npmExitCode -eq 0 -and $script:npmProvidesCommand) {
        $script:npmCommands += ($npmSpecs | Where-Object name -EQ $args[2]).command
      }
    }
    Mock Test-Path { $script:nodeInstalled } -ParameterFilter {
      $LiteralPath -eq (Join-Path $nodeDirectory 'npm.cmd')
    }
    Mock Get-Command {
      if ($script:npmCommands -contains $Name) { [pscustomobject]@{ Name = $Name } }
    } -ParameterFilter { $npmSpecs.command -contains $Name }
    Mock winget {
      switch ($args[0]) {
        'source' {
          $script:sourceCalls.Add(@($args))
          $global:LASTEXITCODE = if ($script:registeredSources -contains $args[3]) { 0 } else { -1978335214 }
          return
        }
        'list' {
          $global:LASTEXITCODE = if ($script:installedRexIds -contains $args[2]) { 0 } else { -1978335212 }
          return
        }
        'uninstall' {
          $script:uninstallCalls.Add($args[2])
          $script:operations.Add("uninstall:$($args[2])")
          $global:LASTEXITCODE = $script:uninstallExitCode
          return
        }
      }
      $script:packageCalls.Add(@($args))
      $script:operations.Add("package:$($args[2])")
      $global:LASTEXITCODE = $script:packageExitCode
    }
    Mock rex {
      $script:rexCalls.Add(@($args))
      $global:LASTEXITCODE = $script:rexExitCode
    }
    Mock Get-ItemProperty {
      if ($script:rexRunValue) { [pscustomobject]@{ 'Rex Server' = 'rex.exe server start' } }
    } -ParameterFilter { $Name -eq 'Rex Server' }
    Mock Remove-ItemProperty { $script:runValueRemoved = $true } -ParameterFilter { $Name -eq 'Rex Server' }
    Mock Start-Process {
      $script:elevatedCalls.Add([pscustomobject]@{ FilePath = $FilePath; Verb = $Verb; Arguments = @($ArgumentList) })
      if ($script:elevatedExitCode -eq 0) {
        $script:registeredSources += $ArgumentList[3]
      }
      [pscustomobject]@{ ExitCode = $script:elevatedExitCode }
    }
    Mock oh-my-posh {
      $fontName = $args[2]
      $script:fontCalls.Add($fontName)
      $script:operations.Add("font:$fontName")
      $global:LASTEXITCODE = $script:fontExitCode
      if ($script:fontExitCode -eq 0 -and $script:registerFonts) {
        $script:installedFamilies += ($fontSpecs | Where-Object name -EQ $fontName).family
      }
    }
    Mock Add-Type {} -ParameterFilter { $AssemblyName -eq 'System.Drawing' }
    Mock New-Object {
      $collection = [pscustomobject]@{
        Families = @($script:installedFamilies | ForEach-Object {
          [pscustomobject]@{ Name = $_ }
        })
      }
      $collection | Add-Member -MemberType ScriptMethod -Name Dispose -Value {} -PassThru
    } -ParameterFilter { $TypeName -eq 'System.Drawing.Text.InstalledFontCollection' }
  }

  AfterEach {
    $env:Path = $script:originalPath
    foreach ($name in $script:originalEnv.Keys) {
      Set-Item -Path "env:$name" -Value $script:originalEnv[$name]
    }
    $global:LASTEXITCODE = $script:originalExitCode
  }

  It 'installs missing fonts only after the declared packages' {
    $script:installedFamilies = @()

    & $bootstrap

    $script:packageCalls.Count | Should -Be $installIds.Count
    for ($index = 0; $index -lt $installIds.Count; $index++) {
      $call = $script:packageCalls[$index]
      $call[0] | Should -Be 'install'
      $call[1] | Should -Be '--id'
      $call[2] | Should -Be $installIds[$index]
      $call[$call.IndexOf('--source') + 1] | Should -Be $installSources[$index]
      $call | Should -Contain '--exact'
      $call | Should -Contain '--no-upgrade'
      $call | Should -Contain '--disable-interactivity'
    }
    @($script:fontCalls) | Should -Be @($fontSpecs.name)
    $script:operations[$installIds.Count + $moduleSpecs.Count] | Should -Be "font:$($fontSpecs[0].name)"
    @($script:installedFamilies) | Should -Be @($fontSpecs.family)
  }

  It 'does not elevate when every extra source is already registered' {
    & $bootstrap

    @($script:sourceCalls | ForEach-Object { $_[3] }) | Should -Be @($sourceSpecs.name)
    $script:elevatedCalls.Count | Should -Be 0
  }

  It 'adds a missing source elevated, as explicit' {
    $script:registeredSources = @()

    & $bootstrap

    $script:elevatedCalls.Count | Should -Be $sourceSpecs.Count
    for ($index = 0; $index -lt $sourceSpecs.Count; $index++) {
      $spec = $sourceSpecs[$index]
      $call = $script:elevatedCalls[$index]
      $call.FilePath | Should -Be 'winget'
      $call.Verb | Should -Be 'RunAs'
      $call.Arguments[0..1] | Should -Be @('source', 'add')
      $call.Arguments[$call.Arguments.IndexOf('--name') + 1] | Should -Be $spec.name
      $call.Arguments[$call.Arguments.IndexOf('--arg') + 1] | Should -Be $spec.arg
      $call.Arguments[$call.Arguments.IndexOf('--type') + 1] | Should -Be $spec.type
      $call.Arguments | Should -Contain '--explicit'
    }
    $script:packageCalls.Count | Should -Be $installIds.Count
  }

  It 'warns, leaves Rex alone, and installs everything else when adding a source fails' {
    $script:registeredSources = @()
    $script:elevatedExitCode = 5
    $script:installedFamilies = @()

    $output = & $bootstrap 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings[0].Message | Should -BeLike "*source $($sourceSpecs[0].name)*exit code 5*"
    $script:packageCalls.Count | Should -Be $packageIds.Count
    $script:moduleCalls.Count | Should -Be $moduleSpecs.Count
    $script:fontCalls.Count | Should -Be $fontSpecs.Count
  }

  It 'warns and carries on when the UAC prompt for a source is cancelled' {
    $script:registeredSources = @()
    Mock Start-Process { throw 'The operation was canceled by the user.' }

    $output = & $bootstrap 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings[0].Message | Should -BeLike "*source $($sourceSpecs[0].name)*canceled by the user*"
    $script:packageCalls.Count | Should -Be $packageIds.Count
  }

  It 'installs the Rex package for rexChannel <Channel>, removing other channels first' -ForEach @(
    @{ Channel = 'preview' }
    @{ Channel = 'snapshot' }
  ) {
    $script:installedRexIds = @($rexChannels.PSObject.Properties.Value)
    $others = @($rexChannels.PSObject.Properties | Where-Object Name -NE $Channel | ForEach-Object Value)

    & (New-Bootstrap @{ email = 'user@example.com'; rexChannel = $Channel })

    $lastInstall = $script:packageCalls[$script:packageCalls.Count - 1]
    $lastInstall[2] | Should -Be $rexChannels.$Channel
    $lastInstall[$lastInstall.IndexOf('--source') + 1] | Should -Be $rexSource
    @($script:uninstallCalls) | Should -Be $others
    $script:operations.IndexOf("uninstall:$($others[0])") |
      Should -BeLessThan $script:operations.IndexOf("package:$($rexChannels.$Channel)")
  }

  It 'leaves other Rex channels alone when they are not installed' {
    & $bootstrap

    $script:uninstallCalls.Count | Should -Be 0
  }

  It 'warns and does not install Rex when another channel cannot be uninstalled' {
    $script:installedRexIds = @($rexChannels.PSObject.Properties.Value)
    $script:uninstallExitCode = 7

    $output = & $bootstrap 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings[0].Message | Should -BeLike "*uninstall*exit code 7*$defaultRexPackageId was not installed*"
    @($script:packageCalls | ForEach-Object { $_[2] }) | Should -Not -Contain $defaultRexPackageId
    $script:moduleCalls.Count | Should -Be $moduleSpecs.Count
  }

  It 'refuses to render an unknown rexChannel' {
    { New-Bootstrap @{ email = 'user@example.com'; rexChannel = 'stable' } } |
      Should -Throw '*Unable to render*'
  }

  It 'with rexServer on, starts Rex at sign-in only when it does not already' -ForEach @(
    @{ AlreadyAtSignIn = $false; ExpectInstall = $true }
    @{ AlreadyAtSignIn = $true;  ExpectInstall = $false }
  ) {
    $script:rexRunValue = $AlreadyAtSignIn

    & (New-Bootstrap @{ email = 'user@example.com'; rexServer = $true })

    if ($ExpectInstall) {
      $script:rexCalls.Count | Should -Be 1
      $script:rexCalls[0] | Should -Be @('server', 'install', '--user')
    } else {
      $script:rexCalls.Count | Should -Be 0
    }
    $script:runValueRemoved | Should -BeFalse
  }

  It 'with rexServer on, warns when rex server install fails' {
    $script:rexExitCode = 3

    $output = & (New-Bootstrap @{ email = 'user@example.com'; rexServer = $true }) 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings[0].Message | Should -BeLike '*rex server install --user*exit code 3*'
  }

  It 'with rexServer <Setting>, removes the sign-in entry if present' -ForEach @(
    @{ Setting = 'off'; Data = @{ email = 'user@example.com'; rexServer = $false } }
    @{ Setting = 'unset'; Data = @{ email = 'user@example.com' } }
  ) {
    $script:rexRunValue = $true

    & (New-Bootstrap $Data)

    $script:runValueRemoved | Should -BeTrue
    $script:rexCalls.Count | Should -Be 0
  }

  It 'with rexServer off, changes nothing when Rex does not start at sign-in' {
    & $bootstrap

    $script:runValueRemoved | Should -BeFalse
    $script:rexCalls.Count | Should -Be 0
  }

  It 'on Microsoft machines, installs missing npm packages with Node.js LTS npm, after winget packages and before fonts' {
    $script:installedFamilies = @()

    & (New-Bootstrap @{ email = 'user@microsoft.com' })

    $script:npmCalls.Count | Should -Be $npmSpecs.Count
    for ($index = 0; $index -lt $npmSpecs.Count; $index++) {
      $script:npmCalls[$index] | Should -Be @('install', '--global', $npmSpecs[$index].name)
      $script:npmFirstPathEntries[$index] | Should -Be $nodeDirectory
    }
    $packageCount = @($script:operations | Where-Object { $_ -like 'package:*' }).Count
    $script:operations[$packageCount] | Should -Be "npm:$($npmSpecs[0].name)"
    $script:operations[$packageCount + $npmSpecs.Count + $moduleSpecs.Count] | Should -Be "font:$($fontSpecs[0].name)"
  }

  It 'on Microsoft machines, skips npm packages whose command is already available' {
    $script:npmCommands = @($npmSpecs.command)

    & (New-Bootstrap @{ email = 'user@microsoft.com' })

    $script:npmCalls.Count | Should -Be 0
  }

  It 'leaves npm alone on non-Microsoft machines' {
    $script:nodeInstalled = $false

    & $bootstrap

    $script:npmCalls.Count | Should -Be 0
  }

  It 'on Microsoft machines, warns and carries on to fonts when <Reason>' -ForEach @(
    @{ Reason = 'Node.js LTS npm is missing'; NodeInstalled = $false; ExitCode = 0; Provides = $true; ExpectedWarning = '*npm is not in*nodejs*'; ExpectNpmCalls = $false }
    @{ Reason = 'npm install fails'; NodeInstalled = $true; ExitCode = 1; Provides = $true; ExpectedWarning = '*npm failed to install*exit code 1*'; ExpectNpmCalls = $true }
    @{ Reason = 'the command is still missing after install'; NodeInstalled = $true; ExitCode = 0; Provides = $false; ExpectedWarning = '*is not on PATH*'; ExpectNpmCalls = $true }
  ) {
    $script:installedFamilies = @()
    $script:nodeInstalled = $NodeInstalled
    $script:npmExitCode = $ExitCode
    $script:npmProvidesCommand = $Provides

    $output = & (New-Bootstrap @{ email = 'user@microsoft.com' }) 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings[0].Message | Should -BeLike $ExpectedWarning
    $script:npmCalls.Count | Should -Be $(if ($ExpectNpmCalls) { $npmSpecs.Count } else { 0 })
    $script:fontCalls.Count | Should -Be $fontSpecs.Count
  }

  It 'on Microsoft machines, installs pi with npm before removing the installer copies, then removes them' {
    New-PiLeftovers
    $script:userPath = "C:\Tools;%LOCALAPPDATA%\pi-node\current\;%USERPROFILE%\bin;$script:piNodePath;C:\Other"
    $env:Path = "$script:piNodePath\current;$script:piBinPath;C:\Windows;$env:Path"

    & (New-Bootstrap @{ email = 'user@microsoft.com' })

    $script:npmCalls | Where-Object { $_[2] -eq '@earendil-works/pi-coding-agent' } | Should -Not -BeNullOrEmpty
    @($script:leftoversAtNpm).Count | Should -Be 3
    $script:pathAtNpm | Should -Not -Contain $script:piBinPath
    $script:pathAtNpm | Should -Not -Contain "$script:piNodePath\current"
    $script:pathAtNpm | Should -Contain 'C:\Windows'
    Test-Path -LiteralPath $script:piNodePath | Should -BeFalse
    Test-Path -LiteralPath $script:piInstallPath | Should -BeFalse
    foreach ($file in 'pi', 'pi.cmd', 'pi.ps1', 'pi-launcher.js') {
      Test-Path -LiteralPath (Join-Path $script:piBinPath $file) | Should -BeFalse
    }
    foreach ($file in 'fd.exe', 'rg.exe') {
      Test-Path -LiteralPath (Join-Path $script:piBinPath $file) | Should -BeTrue
    }
    $script:registryWrites.Count | Should -Be 1
    $script:registryWrites[0].Name | Should -Be 'Path'
    $script:registryWrites[0].Value | Should -Be 'C:\Tools;%USERPROFILE%\bin;C:\Other'
    $script:registryWrites[0].Type | Should -Be 'ExpandString'
    [ChezmoiTest.Broadcast]::Calls.Count | Should -Be 1
    [ChezmoiTest.Broadcast]::Calls[0] | Should -Be '65535:26:Environment:2:5000'
  }

  It 'on Microsoft machines, keeps a pi-node that is in use, warns, and still fixes the user PATH and installs pi' {
    New-PiLeftovers
    $script:userPath = "C:\Tools;$script:piNodePath\current;C:\Other"
    $script:processes = @(
      [pscustomobject]@{ ExecutablePath = (Join-Path $script:piNodePath 'current\node.exe'); CommandLine = 'node.exe pi' }
      [pscustomobject]@{ ExecutablePath = 'C:\Windows\explorer.exe'; CommandLine = 'explorer.exe' }
    )

    $output = & (New-Bootstrap @{ email = 'user@microsoft.com' }) 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings.Count | Should -Be 1
    $warnings[0].Message | Should -BeLike "*$script:piNodePath*chezmoi apply*"
    Test-Path -LiteralPath $script:piNodePath | Should -BeTrue
    Test-Path -LiteralPath $script:piInstallPath | Should -BeFalse
    $script:registryWrites.Count | Should -Be 1
    $script:registryWrites[0].Value | Should -Be 'C:\Tools;C:\Other'
    [ChezmoiTest.Broadcast]::Calls.Count | Should -Be 1
    $script:npmCalls | Where-Object { $_[2] -eq '@earendil-works/pi-coding-agent' } | Should -Not -BeNullOrEmpty
  }

  It 'on Microsoft machines, keeps a managed install and its launchers while a process command line names it' {
    New-PiLeftovers
    $script:processes = @(
      [pscustomobject]@{ ExecutablePath = 'C:\Program Files\nodejs\node.exe'; CommandLine = ($script:piInstallPath.Replace('\', '/').ToUpperInvariant() + '/cli.js') }
    )

    & (New-Bootstrap @{ email = 'user@microsoft.com' }) 3>$null

    Test-Path -LiteralPath $script:piInstallPath | Should -BeTrue
    Test-Path -LiteralPath (Join-Path $script:piBinPath 'pi.cmd') | Should -BeTrue
    Test-Path -LiteralPath $script:piNodePath | Should -BeFalse
  }

  It 'on Microsoft machines, is not blocked by processes in sibling directories that share a name prefix' {
    New-PiLeftovers
    $script:processes = @(
      [pscustomobject]@{ ExecutablePath = "$script:piNodePath`2\current\node.exe"; CommandLine = "$script:piNodePath`2\current\node.exe pi" }
      [pscustomobject]@{ ExecutablePath = 'C:\Program Files\nodejs\node.exe'; CommandLine = "node.exe $script:piInstallPath`2\cli.js" }
    )

    $output = & (New-Bootstrap @{ email = 'user@microsoft.com' }) 3>&1

    @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Count | Should -Be 0
    Test-Path -LiteralPath $script:piNodePath | Should -BeFalse
    Test-Path -LiteralPath $script:piInstallPath | Should -BeFalse
    foreach ($file in 'pi', 'pi.cmd', 'pi.ps1', 'pi-launcher.js') {
      Test-Path -LiteralPath (Join-Path $script:piBinPath $file) | Should -BeFalse
    }
  }

  It 'on Microsoft machines, removes nothing and writes no PATH when npm fails to install pi' {
    New-PiLeftovers
    $script:userPath = "C:\Tools;$script:piNodePath\current"
    $script:npmExitCode = 1

    & (New-Bootstrap @{ email = 'user@microsoft.com' }) 3>$null

    Test-Path -LiteralPath $script:piNodePath | Should -BeTrue
    Test-Path -LiteralPath $script:piInstallPath | Should -BeTrue
    Test-Path -LiteralPath (Join-Path $script:piBinPath 'pi.cmd') | Should -BeTrue
    $script:registryWrites.Count | Should -Be 0
    [ChezmoiTest.Broadcast]::Calls.Count | Should -Be 0
  }

  It 'on Microsoft machines, writes and broadcasts nothing when no installer copy is left' {
    $script:npmCommands = @($npmSpecs.command)

    & (New-Bootstrap @{ email = 'user@microsoft.com' })

    $script:registryWrites.Count | Should -Be 0
    [ChezmoiTest.Broadcast]::Calls.Count | Should -Be 0
    Should -Invoke Get-CimInstance -Times 0 -Exactly
  }

  It 'leaves installer copies of pi alone on non-Microsoft machines' {
    New-PiLeftovers
    $script:userPath = "C:\Tools;$script:piNodePath\current"

    & $bootstrap

    Test-Path -LiteralPath $script:piNodePath | Should -BeTrue
    Test-Path -LiteralPath $script:piInstallPath | Should -BeTrue
    Test-Path -LiteralPath (Join-Path $script:piBinPath 'pi.cmd') | Should -BeTrue
    $script:registryWrites.Count | Should -Be 0
    [ChezmoiTest.Broadcast]::Calls.Count | Should -Be 0
  }

  It 'accepts already-installed packages, skips existing fonts, and rechecks on later runs' {
    $script:packageExitCode = -1978335135

    & $bootstrap
    & $bootstrap

    $script:packageCalls.Count | Should -Be ($installIds.Count * 2)
    $script:fontCalls.Count | Should -Be 0
  }

  It 'warns about each failed package, carries on, and lists the failures at the end' {
    $script:packageExitCode = 1
    $script:installedFamilies = @()

    $output = & $bootstrap 3>&1

    $script:packageCalls.Count | Should -Be $installIds.Count
    $script:moduleCalls.Count | Should -Be $moduleSpecs.Count
    $script:fontCalls.Count | Should -Be $fontSpecs.Count
    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings.Count | Should -Be ($installIds.Count + 1)
    $warnings[0].Message | Should -BeLike "*$($packageIds[0])*exit code 1*"
    $summary = $warnings[$warnings.Count - 1].Message
    $summary | Should -BeLike '*chezmoi apply carries on*'
    foreach ($id in $installIds) {
      $summary | Should -BeLike "*$id*"
    }
  }

  It 'prints no failure summary when everything succeeds' {
    $output = & $bootstrap 3>&1

    @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Count | Should -Be 0
  }

  It 'warns and skips fonts when oh-my-posh is missing, but carries on' {
    $script:installedFamilies = @()
    $script:rexRunValue = $true
    Mock Get-Command { $null } -ParameterFilter { $Name -eq 'oh-my-posh' }

    $output = & $bootstrap 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings[0].Message | Should -BeLike '*oh-my-posh is not available*'
    $script:fontCalls.Count | Should -Be 0
    $script:moduleCalls.Count | Should -Be $moduleSpecs.Count
    $script:runValueRemoved | Should -BeTrue
  }

  It 'installs PowerShell modules with pwsh, non-interactively, after winget packages and before fonts' {
    $script:installedFamilies = @()

    & $bootstrap

    @($script:moduleCalls | ForEach-Object { $_[$_.IndexOf('-args') + 1] }) | Should -Be $moduleSpecs
    foreach ($call in $script:moduleCalls) {
      $call | Should -Contain '-NoProfile'
      $call | Should -Contain '-NonInteractive'
      $call[$call.IndexOf('-Command') + 1] | Should -BeOfType [scriptblock]
    }
    $packageCount = @($script:operations | Where-Object { $_ -like 'package:*' }).Count
    $script:operations[$packageCount] | Should -Be "module:$($moduleSpecs[0])"
    $script:operations[$packageCount + $moduleSpecs.Count] | Should -Be "font:$($fontSpecs[0].name)"
  }

  Context 'PowerShell module install' {
    BeforeEach {
      & $bootstrap
      $call = $script:moduleCalls[0]
      $script:installBlock = $call[$call.IndexOf('-Command') + 1]
      $script:module = $call[$call.IndexOf('-args') + 1]
      $script:repositoriesWithModule = @('PSGallery', 'azure-powershell')
      $script:installedModule = $true
      Mock Get-Module { $null } -ParameterFilter { $ListAvailable }
      Mock Get-PSResourceRepository {
        [pscustomobject]@{ Name = 'azure-powershell'; Priority = 1 }
        [pscustomobject]@{ Name = 'PSGallery'; Priority = 50 }
        [pscustomobject]@{ Name = 'MicrosoftArtifactRegistry'; Priority = 0 }
      }
      Mock Find-PSResource {
        if ($script:repositoriesWithModule -contains $Repository) { [pscustomobject]@{ Name = $Name } }
      }
      Mock Install-PSResource {}
      Mock Get-InstalledPSResource { if ($script:installedModule) { [pscustomobject]@{ Name = $Name } } }
    }

    It 'does nothing when the module is already available' {
      Mock Get-Module { [pscustomobject]@{ Name = $Name } } -ParameterFilter { $ListAvailable }

      & $script:installBlock $script:module

      Should -Invoke Install-PSResource -Exactly -Times 0
    }

    It 'installs from PSGallery when it is registered, for the current user, trusting it for that install only' {
      & $script:installBlock $script:module

      Should -Invoke Install-PSResource -Exactly -Times 1 -ParameterFilter {
        $Name -eq $script:module -and $Repository -eq 'PSGallery' -and $Scope -eq 'CurrentUser' -and $TrustRepository
      }
    }

    It 'installs from the first repository by priority that has the module when PSGallery is not registered' {
      Mock Get-PSResourceRepository {
        [pscustomobject]@{ Name = 'azure-powershell'; Priority = 1 }
        [pscustomobject]@{ Name = 'MicrosoftArtifactRegistry'; Priority = 0 }
      }

      & $script:installBlock $script:module

      Should -Invoke Install-PSResource -Exactly -Times 1 -ParameterFilter { $Repository -eq 'azure-powershell' }
    }

    It 'accepts errors from the repository when the module still installs' {
      Mock Install-PSResource { Write-Error 'Path to the Azure Artifacts Credential Provider is null or empty.' }

      { & $script:installBlock $script:module } | Should -Not -Throw
    }

    It 'fails when <Case>' -ForEach @(
      @{ Case = 'no repository has the module'; Repositories = @(); Installed = $true; Expected = '*No registered PowerShell repository has*' }
      @{ Case = 'the module is not installed afterwards'; Repositories = @('PSGallery'); Installed = $false; Expected = '*did not install*from PSGallery*' }
    ) {
      $script:repositoriesWithModule = $Repositories
      $script:installedModule = $Installed

      { & $script:installBlock $script:module } | Should -Throw $Expected
    }
  }

  It 'warns and still installs fonts when a PowerShell module install fails' {
    $script:moduleExitCode = 1
    $script:installedFamilies = @()

    $output = & $bootstrap 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings[0].Message | Should -BeLike "*module $($moduleSpecs[0])*exit code 1*"
    $script:moduleCalls.Count | Should -Be $moduleSpecs.Count
    $script:fontCalls.Count | Should -Be $fontSpecs.Count
  }

  It 'warns and tries the other fonts when font installation <Reason>' -ForEach @(
    @{ Reason = 'returns a failure'; ExitCode = 17; ExpectedWarning = '*exit code 17*' }
    @{ Reason = 'does not register the requested family'; ExitCode = 0; ExpectedWarning = '*is not available*' }
  ) {
    $script:installedFamilies = @()
    $script:fontExitCode = $ExitCode
    $script:registerFonts = $false

    $output = & $bootstrap 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings[0].Message | Should -BeLike $ExpectedWarning
    $script:fontCalls.Count | Should -Be $fontSpecs.Count
  }

  It 'reports a missing WinGet prerequisite without attempting installation' {
    Mock Get-Command { $null } -ParameterFilter { $Name -eq 'winget' }

    { & $bootstrap } | Should -Throw '*Install App Installer*'

    $script:packageCalls.Count | Should -Be 0
    $script:sourceCalls.Count | Should -Be 0
    $script:moduleCalls.Count | Should -Be 0
    $script:fontCalls.Count | Should -Be 0
  }

  It 'does not render Windows provisioning on <OperatingSystem>' -ForEach @(
    @{ OperatingSystem = 'linux' }
    @{ OperatingSystem = 'darwin' }
  ) {
    $overridePath = Join-Path $TestDrive "$OperatingSystem.json"
    @{ chezmoi = @{ os = $OperatingSystem } } | ConvertTo-Json |
      Set-Content -LiteralPath $overridePath
    $output = & chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $templatePath
    $LASTEXITCODE | Should -Be 0
    ($output -join "`n").Trim() | Should -BeNullOrEmpty
  }
}

Describe 'Windows package gates' {
  It 'installs optional apps: <OptionalApps>, non-Microsoft apps for <Email>, Microsoft-only apps otherwise' -ForEach @(
    @{ OptionalApps = $true;  Email = 'user@example.com';   ExpectOptional = $true;  ExpectNonMicrosoft = $true }
    @{ OptionalApps = $false; Email = 'user@example.com';   ExpectOptional = $false; ExpectNonMicrosoft = $true }
    @{ OptionalApps = $true;  Email = 'user@microsoft.com'; ExpectOptional = $true;  ExpectNonMicrosoft = $false }
    @{ OptionalApps = $false; Email = 'user@MICROSOFT.COM'; ExpectOptional = $false; ExpectNonMicrosoft = $false }
    @{ OptionalApps = $false; Email = 'user@microsoft.com.example.org'; ExpectOptional = $false; ExpectNonMicrosoft = $true }
  ) {
    $rendered = Get-RenderedPackageIds @{ email = $Email; optionalApps = $OptionalApps }

    $expected = @($requiredPackageIds)
    if ($ExpectOptional) { $expected += $optionalPackageIds }
    if ($ExpectNonMicrosoft) { $expected += $nonMicrosoftPackageIds } else { $expected += $microsoftPackageIds }
    $rendered | Should -Be $expected
  }

  It 'keeps installing optional apps when optionalApps has not been set' {
    $overridePath = Join-Path $TestDrive 'no-gate.json'
    @{ email = 'user@example.com' } | ConvertTo-Json | Set-Content -LiteralPath $overridePath
    $configPath = Join-Path $TestDrive 'empty.toml'
    Set-Content -LiteralPath $configPath -Value ''
    $output = & chezmoi --source $repositoryRoot --config $configPath --override-data-file $overridePath execute-template --file $templatePath
    $LASTEXITCODE | Should -Be 0
    foreach ($id in $optionalPackageIds) {
      ($output -join "`n") | Should -Match ([regex]::Escape("`"$id`""))
    }
  }

  It 'ignores optional app configuration only when optionalApps is false' {
    $ignorePath = Join-Path $repositoryRoot '.chezmoiignore'
    foreach ($case in @(@{ Value = $true; Ignored = $false }, @{ Value = $false; Ignored = $true })) {
      $overridePath = Join-Path $TestDrive 'ignore.json'
      @{ email = 'user@example.com'; optionalApps = $case.Value } | ConvertTo-Json |
        Set-Content -LiteralPath $overridePath
      $output = (& chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $ignorePath) -join "`n"
      $LASTEXITCODE | Should -Be 0
      if ($case.Ignored) {
        $output | Should -Match '(?m)^\.logseq-og\r?$'
      } else {
        $output | Should -Not -Match '(?m)^\.logseq-og\r?$'
      }
    }
  }
}
