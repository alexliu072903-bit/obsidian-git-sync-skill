$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$script = Join-Path $PSScriptRoot '../scripts/setup.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) "sync-test-$([Guid]::NewGuid())"
$env:GIT_CONFIG_NOSYSTEM = '1'; $env:GIT_CONFIG_GLOBAL = Join-Path $root 'empty-config'
$env:GIT_AUTHOR_NAME = 'Fixture'; $env:GIT_AUTHOR_EMAIL = 'fixture@example.test'
$env:GIT_COMMITTER_NAME = 'Fixture'; $env:GIT_COMMITTER_EMAIL = 'fixture@example.test'
function G([string[]]$a) { $ErrorActionPreference = 'Continue'; $r = @(& git @a 2>&1); if ($LASTEXITCODE) { throw ("git $($a -join ' ') failed: " + ($r -join "`n")) }; return $r }
function Assert($condition, $message) { if (-not $condition) { throw $message } }
function Case($name) {
    Write-Host "Fixture: $name"
    $script:case = Join-Path $root $name; $script:v = Join-Path $case 'vault'; $script:r = Join-Path $case 'remote.git'
    $null = New-Item -ItemType Directory -Path (Join-Path $v '.obsidian') -Force
    $null = G @('init', '--bare', '-q', $r)
}
function Run([string[]]$a, [bool]$success = $true) {
    $ErrorActionPreference = 'Continue'
    $engine = (Get-Process -Id $PID).Path
    # Parameter splatting in a child script preserves empty strings on Windows PowerShell 5.1.
    $env:SYNC_SCRIPT = $script; $env:SYNC_VAULT = $v; $env:SYNC_REMOTE = $r
    $env:SYNC_ARGUMENTS = ConvertTo-Json -InputObject @($a) -Compress
    $launcher = Join-Path $case 'invoke.ps1'
    [IO.File]::WriteAllText($launcher, @'
$params = @{ VaultPath = $env:SYNC_VAULT; RemoteUrl = $env:SYNC_REMOTE }
[string[]]$arguments = ConvertFrom-Json $env:SYNC_ARGUMENTS
for ($i = 0; $i -lt $arguments.Count; $i++) {
    $key = $arguments[$i].TrimStart('-')
    if ($key -eq 'DryRun') { $params[$key] = $true } else { $i++; $params[$key] = $arguments[$i] }
}
$before = (Get-Location).Path
& $env:SYNC_SCRIPT @params
if (-not $?) { exit 1 }
if ((Get-Location).Path -ne $before) { throw 'Caller location was not restored' }
'@, (New-Object Text.UTF8Encoding($false)))
    $output = @(& $engine -NoProfile -ExecutionPolicy Bypass -File $launcher 2>&1)
    $code = $LASTEXITCODE
    Assert (($code -eq 0) -eq $success) "Unexpected exit $code`: $($output -join "`n")"
    return ($output -join "`n")
}
try {
    Case full
    Set-Content (Join-Path $v 'n.md') note; Set-Content (Join-Path $v '.gitignore') '*.secret'
    Set-Content (Join-Path $v 'token.secret') secret; Set-Content (Join-Path $v '.obsidian/config.json') private
    $null = Run @(); Assert (((G @('-C', $v, 'ls-files')) -join '|') -eq '.gitignore|n.md') 'Excluded file committed'
    $null = Run @(); Assert ((G @('-C', $v, 'rev-list', '--count', 'HEAD')) -eq '1') 'Repeated run added commit'
    $null = Run @('-IncludeFolders', '')
    $null = Run @('-IncludeFolders', '   ')
    Case comma
    $null = Run @('-IncludeFolders', 'a,') $false
    Assert (-not (Test-Path (Join-Path $v '.gitignore'))) 'Comma empty item wrote ignore'
    Case selected
    $null = New-Item -ItemType Directory -Path (Join-Path $v 'Research Notes/Week 1') -Force
    Set-Content (Join-Path $v 'Research Notes/Week 1/n.md') note; Set-Content (Join-Path $v 'private.md') secret
    $null = Run @('-IncludeFolders', 'Research Notes/Week 1')
    Assert (((G @('-C', $v, 'ls-files')) -join '|') -eq '.gitignore|Research Notes/Week 1/n.md') 'Nested path scope failed'
    Case unicode
    $folder = "Research Notes/$([char]0x7b14)$([char]0x8bb0)"
    $null = New-Item -ItemType Directory -Path (Join-Path $v $folder) -Force
    Set-Content -LiteralPath (Join-Path $v "$folder/n.md") note
    $null = Run @('-IncludeFolders', $folder)
    $bytes = [IO.File]::ReadAllBytes((Join-Path $v '.gitignore'))
    Assert (-not ($bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191)) 'Unexpected ignore BOM'
    $null = G @('-C', $v, 'cat-file', '-e', "HEAD:$folder/n.md")
    Case staged
    $null = G @('-C', $v, 'init', '-q'); Set-Content (Join-Path $v 'private.md') secret; $null = G @('-C', $v, 'add', '.')
    $before = G @('-C', $v, 'write-tree'); $null = Run @() $false
    Assert ((G @('-C', $v, 'write-tree')) -eq $before) 'Pre-staged index changed'; Assert (-not (Test-Path (Join-Path $v '.gitignore'))) 'Wrote before refusal'
    Case history
    $null = New-Item -ItemType Directory -Path (Join-Path $v 'share'); Set-Content (Join-Path $v 'share/n.md') note; Set-Content (Join-Path $v 'private.md') secret
    $null = G @('-C', $v, 'init', '-q'); $null = G @('-C', $v, 'add', '.'); $null = G @('-C', $v, 'commit', '-qm', 'initial')
    $null = G @('-C', $v, 'rm', 'private.md'); $null = G @('-C', $v, 'commit', '-qm', 'delete')
    $null = Run @('-IncludeFolders', 'share') $false; Assert (-not (Test-Path (Join-Path $v '.gitignore'))) 'History refusal wrote ignore'
    Case dry
    Set-Content (Join-Path $v '.gitignore') '# original'; $before = [IO.File]::ReadAllBytes((Join-Path $v '.gitignore'))
    $null = Run @('-DryRun'); Assert (-not (Test-Path (Join-Path $v '.git'))) 'Dry run initialized repository'
    Assert ([Convert]::ToBase64String($before) -eq [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $v '.gitignore')))) 'Dry run wrote file'
    Case origin
    $null = G @('-C', $v, 'init', '-q'); $null = G @('-C', $v, 'remote', 'add', 'origin', 'wrong')
    $null = Run @() $false; Assert ((G @('-C', $v, 'remote', 'get-url', 'origin')) -eq 'wrong') 'Origin changed'
    Case branch
    $null = G @('-C', $v, 'init', '-q', '-b', 'notes'); $null = Run @('-Branch', 'main') $false
    Assert ((G @('-C', $v, 'symbolic-ref', '--short', 'HEAD')) -eq 'notes') 'Branch changed'
    Case parent
    $null = G @('-C', $case, 'init', '-q'); $null = Run @() $false
    Assert (-not (Test-Path (Join-Path $v '.gitignore'))) 'Parent-root refusal wrote ignore'
    Case reject
    $hook = Join-Path $r 'hooks/pre-receive'; [IO.File]::WriteAllText($hook, "#!/bin/sh`nexit 1`n", [Text.UTF8Encoding]::new($false))
    Set-Content (Join-Path $v 'n.md') note
    $output = Run @() $false; $null = G @('-C', $v, 'rev-parse', 'HEAD'); Assert (-not $output.Contains('Done!')) 'Push failure reported success'
    Write-Host 'Windows PowerShell sync fixtures passed'
} finally { Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue }
