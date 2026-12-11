BeforeAll {
  $repositoryRoot = Split-Path -Parent $PSScriptRoot
  $templatePath = Join-Path $repositoryRoot 'run_after_windows-powershell-modules.ps1.tmpl'
  $rendered = & chezmoi --source $repositoryRoot execute-template --file $templatePath
  if ($LASTEXITCODE -ne 0) {
    throw 'Unable to render the PowerShell modules script.'
  }
  $modulesScript = [scriptblock]::Create(($rendered -join "`n"))
  $utf8 = New-Object Text.UTF8Encoding $false

  function Add-File($Path, $Content) {
    New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
    [IO.File]::WriteAllText($Path, $Content, $utf8)
  }
}

Describe 'PowerShell modules' {
  BeforeEach {
    Mock Write-Host {}
    $documents = Join-Path $TestDrive 'Documents'
    $localAppData = Join-Path $TestDrive 'Local'
    $legacy = Join-Path $documents 'PowerShell\Modules'
    $local = Join-Path $localAppData 'PowerShell\Modules'
    $staging = Join-Path $localAppData 'PowerShell\ModulesStaging'
    $config = Join-Path $documents 'PowerShell\powershell.config.json'
    Remove-Item -LiteralPath $documents, $localAppData -Recurse -Force -ErrorAction SilentlyContinue
  }

  It 'copies modules and sets PSModulePath while keeping other settings' {
    Add-File (Join-Path $legacy 'ModA\1.0\ModA.psd1') 'a'
    Add-File (Join-Path $legacy 'ModB\2.0\ModB.psd1') 'b'
    Add-File $config '{"Microsoft.PowerShell:ExecutionPolicy":"Unrestricted","PowerShellPolicies":{"ScriptExecution":{"ExecutionPolicy":"RemoteSigned"}},"ExperimentalFeatures":["PSCommandNotFoundSuggestion"]}'

    & $modulesScript -Documents $documents -LocalAppData $localAppData

    [IO.File]::ReadAllText((Join-Path $local 'ModA\1.0\ModA.psd1')) | Should -Be 'a'
    [IO.File]::ReadAllText((Join-Path $local 'ModB\2.0\ModB.psd1')) | Should -Be 'b'
    Join-Path $legacy 'ModA\1.0\ModA.psd1' | Should -Exist
    Join-Path $legacy 'ModB\2.0\ModB.psd1' | Should -Exist
    $staging | Should -Not -Exist

    $bytes = [IO.File]::ReadAllBytes($config)
    ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should -BeFalse
    $settings = [IO.File]::ReadAllText($config) | ConvertFrom-Json
    $settings.PSModulePath | Should -BeExactly '%LOCALAPPDATA%\PowerShell\Modules'
    $settings.'Microsoft.PowerShell:ExecutionPolicy' | Should -Be 'Unrestricted'
    $settings.PowerShellPolicies.ScriptExecution.ExecutionPolicy | Should -Be 'RemoteSigned'
    @($settings.ExperimentalFeatures) | Should -Be @('PSCommandNotFoundSuggestion')
  }

  It 'changes nothing on a second run' {
    Add-File (Join-Path $legacy 'ModA\1.0\ModA.psd1') 'a'
    Add-File $config '{ "PSModulePath":   "%LOCALAPPDATA%\\PowerShell\\Modules",   "Other": 1 }'
    $before = [IO.File]::ReadAllBytes($config)
    & $modulesScript -Documents $documents -LocalAppData $localAppData
    Add-File (Join-Path $local 'ModA\sentinel.txt') 'keep'

    & $modulesScript -Documents $documents -LocalAppData $localAppData

    [IO.File]::ReadAllBytes($config) | Should -Be $before
    Join-Path $local 'ModA\sentinel.txt' | Should -Exist
  }

  It 'does not overwrite a module that already exists locally' {
    Add-File (Join-Path $legacy 'ModA\1.0\ModA.psd1') 'legacy'
    Add-File (Join-Path $local 'ModA\1.0\ModA.psd1') 'local'

    & $modulesScript -Documents $documents -LocalAppData $localAppData

    [IO.File]::ReadAllText((Join-Path $local 'ModA\1.0\ModA.psd1')) | Should -Be 'local'
  }

  It 'cleans up stale staging and completes the module' {
    Add-File (Join-Path $legacy 'ModA\1.0\ModA.psd1') 'a'
    Add-File (Join-Path $legacy 'ModA\1.0\ModA.dll') 'dll'
    Add-File (Join-Path $staging 'ModA\1.0\ModA.psd1') 'par'

    & $modulesScript -Documents $documents -LocalAppData $localAppData

    [IO.File]::ReadAllText((Join-Path $local 'ModA\1.0\ModA.psd1')) | Should -Be 'a'
    Join-Path $local 'ModA\1.0\ModA.dll' | Should -Exist
    $staging | Should -Not -Exist
  }

  It 'creates a missing config with only PSModulePath, even without a legacy dir' {
    { & $modulesScript -Documents $documents -LocalAppData $localAppData } | Should -Not -Throw

    $settings = [IO.File]::ReadAllText($config) | ConvertFrom-Json
    @($settings.PSObject.Properties.Name) | Should -Be @('PSModulePath')
    $settings.PSModulePath | Should -BeExactly '%LOCALAPPDATA%\PowerShell\Modules'
  }

  It 'throws on invalid JSON and leaves the file unchanged' {
    Add-File $config '{ not json'

    { & $modulesScript -Documents $documents -LocalAppData $localAppData } | Should -Throw

    [IO.File]::ReadAllText($config) | Should -Be '{ not json'
  }

  It 'renders to nothing on <Os>' -ForEach @(
    @{ Os = 'linux' }
    @{ Os = 'darwin' }
  ) {
    $overridePath = Join-Path $TestDrive 'os.json'
    @{ chezmoi = @{ os = $Os } } | ConvertTo-Json | Set-Content -LiteralPath $overridePath
    $output = & chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $templatePath
    $LASTEXITCODE | Should -Be 0
    ($output -join '').Trim() | Should -BeNullOrEmpty
  }
}
