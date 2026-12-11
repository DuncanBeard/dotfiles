BeforeAll {
  $repositoryRoot = Split-Path -Parent $PSScriptRoot
  $templatePath = Join-Path $repositoryRoot 'run_after_windows-admin-settings.ps1.tmpl'
  $rendered = & chezmoi --source $repositoryRoot execute-template --file $templatePath
  if ($LASTEXITCODE -ne 0) {
    throw 'Unable to render the machine-wide Windows settings script.'
  }
  $adminScript = [scriptblock]::Create(($rendered -join "`n"))

  $policies = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows'
  $explorerPolicies = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
  $appraiserTask = '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser Exp'

  $expected = @{
    "$policies\DataCollection|AllowTelemetry" = 0
    "$policies\DataCollection|DoNotShowFeedbackNotifications" = 1
    "$policies\AppCompat|AITEnable" = 0
    "$policies\WindowsAI|AllowRecallEnablement" = 0
    "$policies\AppPrivacy|LetAppsSyncWithDevices" = 2
    "$policies\Personalization|NoLockScreenCamera" = 1
    "$explorerPolicies|SettingsPageVisibility" = 'hide:home'
    "$explorerPolicies|AllowOnlineTips" = 0
    'HKLM:\SOFTWARE\Microsoft\OEM\Device\Capture|NoPhysicalCameraLED' = 1
  }
}

Describe 'Machine-wide Windows settings' {
  BeforeEach {
    $script:registry = @{}
    $script:writes = [System.Collections.Generic.List[string]]::new()
    $script:services = @{ DiagTrack = 'Automatic' }
    $script:tasks = @{ $appraiserTask = 'Ready' }
    $script:elevations = [System.Collections.Generic.List[object]]::new()
    $script:elevatedExitCode = 0

    Mock Get-ItemProperty {
      $key = "$($Path[0])|$($Name[0])"
      if ($script:registry.ContainsKey($key)) {
        [pscustomobject]@{ $Name[0] = $script:registry[$key] }
      }
    }
    Mock Set-ItemProperty {
      $script:registry["$Path|$Name"] = $Value
      $script:writes.Add("$Path|$Name")
    }
    Mock Test-Path { $true }
    Mock New-Item {}
    Mock Write-Host {}
    Mock Get-Service {
      if ($script:services.ContainsKey($Name[0])) {
        [pscustomobject]@{ Name = $Name[0]; StartType = $script:services[$Name[0]] }
      }
    }
    Mock Set-Service { $script:services[$Name] = "$StartupType" }
    Mock Stop-Service {}
    Mock Get-ScheduledTask {
      $key = "$($TaskPath[0])$($TaskName[0])"
      if ($script:tasks.ContainsKey($key)) {
        [pscustomobject]@{ TaskName = $TaskName[0]; State = $script:tasks[$key] }
      }
    }
    Mock Disable-ScheduledTask { $script:tasks["$TaskPath$TaskName"] = 'Disabled' }
    Mock Start-Process {
      $script:elevations.Add(@($ArgumentList))
      [pscustomobject]@{ ExitCode = $script:elevatedExitCode }
    } -ParameterFilter { $Verb -eq 'RunAs' }
  }

  It 'neither elevates nor changes anything when every setting is already applied' {
    foreach ($key in $expected.Keys) { $script:registry[$key] = $expected[$key] }
    $script:services.DiagTrack = 'Disabled'
    $script:tasks[$appraiserTask] = 'Disabled'

    & $adminScript

    $script:elevations.Count | Should -Be 0
    $script:writes.Count | Should -Be 0
    Should -Invoke Write-Host -Times 0 -Exactly
  }

  It 'lists what differs and elevates once, without changing anything unelevated' {
    & $adminScript

    $script:elevations.Count | Should -Be 1
    $script:elevations[0] | Should -Contain '-File'
    $script:elevations[0] | Should -Contain '-Apply'
    $script:writes.Count | Should -Be 0
    Should -Invoke Set-Service -Times 0 -Exactly
    Should -Invoke Disable-ScheduledTask -Times 0 -Exactly
    Should -Invoke Write-Host -Times ($expected.Count + 2) -Exactly -ParameterFilter { "$Object" -like '*(requires administrator)' }
    Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { "$Object" -like 'Restart Windows*Recall*' }
  }

  It 'does not ask for a restart when Recall is already removed' {
    foreach ($key in $expected.Keys) { $script:registry[$key] = $expected[$key] }

    & $adminScript

    $script:elevations.Count | Should -Be 1
    Should -Invoke Write-Host -Times 0 -Exactly -ParameterFilter { "$Object" -like 'Restart Windows*' }
  }

  It 'warns and carries on when the elevated run fails' {
    $script:elevatedExitCode = 1

    $output = & $adminScript 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings.Count | Should -Be 1
    $warnings[0].Message | Should -BeLike '*exit code 1*next apply tries again*'
    Should -Invoke Write-Host -Times 0 -Exactly -ParameterFilter { "$Object" -like 'Restart Windows*' }
  }

  It 'warns and carries on when the UAC prompt is cancelled' {
    Mock Start-Process { throw 'The operation was canceled by the user.' } -ParameterFilter { $Verb -eq 'RunAs' }

    $output = & $adminScript 3>&1

    $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $warnings.Count | Should -Be 1
    $warnings[0].Message | Should -BeLike '*canceled by the user*'
  }

  It 'applies only what differs when run elevated with -Apply' {
    foreach ($key in $expected.Keys) { $script:registry[$key] = $expected[$key] }
    $script:registry.Remove("$policies\DataCollection|AllowTelemetry")

    & $adminScript -Apply

    $script:elevations.Count | Should -Be 0
    @($script:writes) | Should -Be @("$policies\DataCollection|AllowTelemetry")
    $script:registry["$policies\DataCollection|AllowTelemetry"] | Should -Be 0
    $script:services.DiagTrack | Should -Be 'Disabled'
    Should -Invoke Stop-Service -Times 1 -Exactly -ParameterFilter { $Name -eq 'DiagTrack' }
    $script:tasks[$appraiserTask] | Should -Be 'Disabled'
  }

  It 'creates policy keys that do not exist yet' {
    Mock Test-Path { $false } -ParameterFilter { $Path -eq "$policies\WindowsAI" }

    & $adminScript -Apply

    Should -Invoke New-Item -Times 1 -Exactly -ParameterFilter { $Path -eq "$policies\WindowsAI" }
    $script:registry["$policies\WindowsAI|AllowRecallEnablement"] | Should -Be 0
  }

  It 'skips a service or scheduled task this edition of Windows does not have' {
    foreach ($key in $expected.Keys) { $script:registry[$key] = $expected[$key] }
    $script:services = @{}
    $script:tasks = @{}

    & $adminScript

    $script:elevations.Count | Should -Be 0
  }

  It 'does not render on <OperatingSystem>' -ForEach @(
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
