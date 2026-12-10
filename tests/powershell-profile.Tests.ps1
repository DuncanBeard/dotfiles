BeforeAll {
  $repositoryRoot = Split-Path -Parent $PSScriptRoot
  $templatePath = Join-Path $repositoryRoot 'dot_powershell\profile.ps1.tmpl'

  function Set-PSReadLineOption {
    param([string]$HistorySavePath)
    throw 'History configuration must be mocked during tests.'
  }
}

Describe 'PowerShell history location' {
  BeforeEach {
    Mock Set-PSReadLineOption {}
  }

  It 'uses <Folder> for <Email>' -ForEach @(
    @{ Email = 'user@microsoft.com'; Folder = 'OneDrive - Microsoft' }
    @{ Email = 'user@MICROSOFT.COM'; Folder = 'OneDrive - Microsoft' }
    @{ Email = 'user@outlook.com'; Folder = 'OneDrive' }
    @{ Email = 'user@microsoft.com.example.org'; Folder = 'OneDrive' }
  ) {
    $overridePath = Join-Path $TestDrive 'email.json'
    @{ email = $Email } | ConvertTo-Json | Set-Content -LiteralPath $overridePath
    $rendered = & chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $templatePath
    $LASTEXITCODE | Should -Be 0

    $tokens = $null
    $parseErrors = $null
    $profileAst = [System.Management.Automation.Language.Parser]::ParseInput(
      ($rendered -join "`n"), [ref]$tokens, [ref]$parseErrors
    )
    $parseErrors | Should -BeNullOrEmpty
    $historyCommand = $profileAst.Find({
      param($node)
      $node -is [System.Management.Automation.Language.CommandAst] -and
        $node.GetCommandName() -eq 'Set-PSReadLineOption'
    }, $true)
    $historyCommand | Should -Not -BeNullOrEmpty

    & ([scriptblock]::Create($historyCommand.Extent.Text))

    Should -Invoke Set-PSReadLineOption -Exactly -Times 1 -ParameterFilter {
      $HistorySavePath -eq "$HOME\$Folder\PowerShell\history.txt"
    }
  }
}

Describe 'Pi installer mode' {
  It 'sets PI_LEGACY_INSTALL only for <Email>' -ForEach @(
    @{ Email = 'user@microsoft.com'; Enabled = $true }
    @{ Email = 'user@MICROSOFT.COM'; Enabled = $true }
    @{ Email = 'user@outlook.com'; Enabled = $false }
  ) {
    $overridePath = Join-Path $TestDrive 'email.json'
    @{ email = $Email } | ConvertTo-Json | Set-Content -LiteralPath $overridePath
    $rendered = & chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $templatePath
    $LASTEXITCODE | Should -Be 0

    $parseErrors = $null
    $profileAst = [System.Management.Automation.Language.Parser]::ParseInput(
      ($rendered -join "`n"), [ref]$null, [ref]$parseErrors
    )
    $parseErrors | Should -BeNullOrEmpty
    $assignment = $profileAst.Find({
      param($node)
      $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -eq '$env:PI_LEGACY_INSTALL'
    }, $true)

    if ($Enabled) {
      $assignment.Right.Extent.Text | Should -Be '"1"'
    } else {
      $assignment | Should -BeNullOrEmpty
    }
  }
}

Describe 'fzf and zoxide' {
  BeforeAll {
    $overridePath = Join-Path $TestDrive 'fzf-email.json'
    @{ email = 'user@example.com' } | ConvertTo-Json | Set-Content -LiteralPath $overridePath
    $rendered = & chezmoi --source $repositoryRoot --override-data-file $overridePath execute-template --file $templatePath
    if ($LASTEXITCODE -ne 0) { throw 'Unable to render the PowerShell profile.' }
    $parseErrors = $null
    $script:profileAst = [System.Management.Automation.Language.Parser]::ParseInput(
      ($rendered -join "`n"), [ref]$null, [ref]$parseErrors
    )
    if ($parseErrors) { throw "Profile does not parse: $($parseErrors[0])" }

    function Get-ToolBlock([string]$Tool) {
      $script:profileAst.Find({
        param($node)
        $node -is [System.Management.Automation.Language.IfStatementAst] -and
          $node.Clauses[0].Item1.Extent.Text -eq "Get-Command $Tool -ErrorAction SilentlyContinue"
      }, $false)
    }
    function Get-CommandLine([string]$Name) {
      $script:profileAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq $Name
      }, $true) | Select-Object -First 1
    }
  }

  It 'sets up <Tool> only when <Tool> is installed' -ForEach @(
    @{ Tool = 'fzf'; Inside = 'Set-PsFzfOption' }
    @{ Tool = 'zoxide'; Inside = 'zoxide' }
  ) {
    $block = Get-ToolBlock $Tool
    $block | Should -Not -BeNullOrEmpty
    $block.Clauses[0].Item2.Extent.Text | Should -Match ([regex]::Escape($Inside))
  }

  It 'binds PSFzf to Ctrl+T for files and Ctrl+R for history' {
    $options = (Get-CommandLine 'Set-PsFzfOption').Extent.Text
    $options | Should -Match "-PSReadlineChordProvider 'Ctrl\+t'"
    $options | Should -Match "-PSReadlineChordReverseHistory 'Ctrl\+r'"
  }

  It 'initializes zoxide after oh-my-posh, so its prompt hook wraps the oh-my-posh prompt' {
    $ompLine = (Get-CommandLine 'oh-my-posh').Extent.StartLineNumber
    $zoxideLine = (Get-ToolBlock 'zoxide').Extent.StartLineNumber
    $zoxideLine | Should -BeGreaterThan $ompLine
  }
}
