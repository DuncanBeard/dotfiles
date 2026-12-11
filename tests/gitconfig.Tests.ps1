BeforeAll {
  $repositoryRoot = Split-Path -Parent $PSScriptRoot
  $templatePath = Join-Path $repositoryRoot 'dot_gitconfig.tmpl'

  # The rendered .gitconfig as `git config --list` reads it.
  function Get-GitSettings {
    param([string]$Email)
    $overridePath = Join-Path $TestDrive 'email.json'
    @{ email = $Email } | ConvertTo-Json | Set-Content -LiteralPath $overridePath
    $rendered = & chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $templatePath
    if ($LASTEXITCODE -ne 0) {
      throw 'Unable to render .gitconfig.'
    }
    $configPath = Join-Path $TestDrive 'gitconfig'
    Set-Content -LiteralPath $configPath -Value ($rendered -join "`n")
    $settings = @(git config --file $configPath --list)
    if ($LASTEXITCODE -ne 0) {
      throw 'git could not read the rendered .gitconfig.'
    }
    $settings
  }
}

Describe '.gitconfig Azure DevOps sign-in' {
  It 'binds each organization to the work address, with its tenant, on work machines' {
    $settings = Get-GitSettings 'user@MICROSOFT.COM'

    $email = ($settings -like 'user.email=*') -replace '^user\.email='
    $bindings = @($settings -like 'credential.azrepos:org/*.username=*')
    $bindings | Should -Not -BeNullOrEmpty
    foreach ($binding in $bindings) {
      $binding -replace '^.*?=' | Should -Be $email
      $org = $binding -replace '^credential\.(azrepos:org/[^.]+)\.username=.*$', '$1'
      $settings -like "credential.$org.azureauthority=https://login.microsoftonline.com/*" | Should -HaveCount 1
    }
  }

  It 'leaves them out for <Email>' -ForEach @(
    @{ Email = 'user@example.com' }
    @{ Email = 'user@microsoft.com.example.org' }
  ) {
    $settings = Get-GitSettings $Email

    $settings -like 'credential.azrepos:*' | Should -BeNullOrEmpty
  }
}
