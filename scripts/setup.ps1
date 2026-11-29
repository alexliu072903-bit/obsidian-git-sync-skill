# Safe scoped Obsidian sync. Windows PowerShell 5.1+ / Git for Windows.
param(
    [Parameter(Mandatory)][string]$VaultPath,
    [Parameter(Mandatory)][string]$RemoteUrl,
    [string]$IncludeFolders = '',
    [string]$Branch = '',
    [string]$CommitMessage = 'sync: update Obsidian notes',
    [switch]$DryRun
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$previousLocation = Get-Location
$oldLocks = $env:GIT_OPTIONAL_LOCKS
$oldConsoleEncoding = [Console]::OutputEncoding
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
$env:GIT_OPTIONAL_LOCKS = '0'
function Invoke-Git([string[]]$Arguments) {
    # Windows PowerShell 5.1 represents native stderr as ErrorRecord even on exit 0.
    $ErrorActionPreference = 'Continue'
    $result = @(& $gitExe @Arguments 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed (exit $LASTEXITCODE): $($result -join "`n")" }
    return $result
}
function Get-GitText([string[]]$Arguments) { return ((Invoke-Git $Arguments) -join "`n") }
function Has-Staged {
    & $gitExe diff --cached --quiet
    if ($LASTEXITCODE -eq 0) { return $false }
    if ($LASTEXITCODE -eq 1) { return $true }
    throw 'Cannot inspect Git index'
}
try {
    $gitCommand = Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $gitCommand) { throw 'Git for Windows is required' }
    $gitExe = $gitCommand.Source
    if (-not (Test-Path -LiteralPath $VaultPath -PathType Container)) { throw 'Vault directory not found' }
    $VaultPath = (Resolve-Path -LiteralPath $VaultPath).ProviderPath.TrimEnd([IO.Path]::DirectorySeparatorChar)
    Set-Location -LiteralPath $VaultPath
    if (Test-Path -LiteralPath '.gitignore') {
        $item = Get-Item -Force -LiteralPath '.gitignore'
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '.gitignore must be an ordinary file' }
    }
    if ($Branch) { $null = Invoke-Git @('check-ref-format', '--branch', $Branch) }
    $ErrorActionPreference = 'Continue'
    $top = @(& $gitExe rev-parse --show-toplevel 2>$null)
    $exists = $LASTEXITCODE -eq 0
    $ErrorActionPreference = 'Stop'
    if ($exists) {
        if ([IO.Path]::GetFullPath(($top -join '')) -ne $VaultPath) { throw 'Vault is inside a parent repository; select the actual Git root' }
        $current = Get-GitText @('symbolic-ref', '--quiet', '--short', 'HEAD')
        if ($Branch -and $Branch -cne $current) { throw 'Explicit branch conflicts with current branch; no refs changed' }
        $Branch = $current
        if (Has-Staged) { throw 'Pre-staged changes found; commit or unstage them yourself' }
        $remotes = @(Invoke-Git @('remote'))
        if ($remotes -contains 'origin') {
            if ((Get-GitText @('remote', 'get-url', '--all', 'origin')) -cne $RemoteUrl -or (Get-GitText @('remote', 'get-url', '--push', '--all', 'origin')) -cne $RemoteUrl) { throw 'Existing origin differs from RemoteUrl; no remote changed' }
        }
    } else {
        if (Test-Path -LiteralPath '.git') { throw 'Invalid Git metadata in vault' }
        if (-not $Branch) { $Branch = 'main' }
    }
    $syncAll = [string]::IsNullOrWhiteSpace($IncludeFolders)
    $folders = @()
    if (-not $syncAll) {
        $folders = @($IncludeFolders -split ',')
        foreach ($folder in $folders) {
            if (-not $folder -or $folder -match '(^[\\/]|[\\:*?\[\]!#\r\n]|(^|/)\.\.?(/|$)|//)' -or $folder.EndsWith('/')) { throw "Unsafe selected path: $folder" }
            if (-not (Test-Path -LiteralPath $folder -PathType Container)) { throw "Directory not found: $folder" }
            # Refuse directory reparse points in the path or subtree, rather than following them.
            $part = ''
            foreach ($segment in ($folder -split '/')) {
                $part = if ($part) { Join-Path $part $segment } else { $segment }
                if ((Get-Item -Force -LiteralPath $part).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Directory link in selected path: $part" }
            }
            $pending = @((Get-Item -LiteralPath $folder).FullName)
            while ($pending.Count -gt 0) {
                $directory = $pending[0]
                $pending = @($pending | Select-Object -Skip 1)
                foreach ($item in @(Get-ChildItem -Force -LiteralPath $directory)) {
                    if ($item.PSIsContainer) {
                        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Directory link inside selected scope: $($item.FullName)" }
                        $pending += $item.FullName
                    }
                }
            }
        }
    }
    function Test-Allowed([string]$Path) {
        if ($Path -ceq '.gitignore') { return $true }
        if ($Path -cmatch '(^|/)(\.obsidian|\.trash|\.DS_Store|Thumbs\.db|\.gitignore\.bak\.[^/]*)(/|$)') { return $false }
        if (-not $syncAll) {
            $matched = $false
            foreach ($folder in $folders) { if ($Path.StartsWith("$folder/", [StringComparison]::Ordinal)) { $matched = $true } }
            if (-not $matched) { return $false }
        }
        if ($exists) {
            & $gitExe check-ignore --no-index -q -- $Path
            if ($LASTEXITCODE -eq 0) { return $false }
            if ($LASTEXITCODE -ne 1) { throw 'Cannot inspect ignore rules' }
        }
        return $true
    }
    if ($exists) {
        $null = & $gitExe rev-parse --verify --quiet HEAD 2>$null
        if ($LASTEXITCODE -eq 0) {
            foreach ($commit in @(Invoke-Git @('rev-list', 'HEAD'))) {
                foreach ($path in ((Get-GitText @('ls-tree', '-r', '--name-only', '-z', "$commit")) -split "`0")) {
                    if ($path -and -not (Test-Allowed $path)) { throw "Reachable history contains excluded path: $path. Resolve scope/history manually; nothing changed" }
                }
            }
        }
    }
    $begin = '# BEGIN obsidian-git-sync managed scope'
    $end = '# END obsidian-git-sync managed scope'
    $userLines = @()
    if (Test-Path -LiteralPath '.gitignore') {
        $inside = $false; $seen = $false
        foreach ($line in [IO.File]::ReadAllLines((Join-Path $VaultPath '.gitignore'))) {
            if ($line -ceq $begin) { if ($inside -or $seen) { throw 'Malformed managed ignore block' }; $inside = $true; $seen = $true; continue }
            if ($line -ceq $end) { if (-not $inside) { throw 'Malformed managed ignore block' }; $inside = $false; continue }
            if (-not $inside) { $userLines += $line }
        }
        if ($inside) { throw 'Malformed managed ignore block' }
    }
    $lines = @($begin)
    if (-not $syncAll) {
        $lines += @('/*', '!/.gitignore')
        $parents = @()
        foreach ($folder in $folders) {
            $parent = $folder
            while ($parent.Contains('/')) { $parent = $parent.Substring(0, $parent.LastIndexOf('/')); $parents += $parent }
        }
        foreach ($parent in @($parents | Sort-Object @{Expression={($_ -split '/').Count}}, @{Expression={$_}} -Unique)) { $lines += @("!/$parent/", "/$parent/*") }
        foreach ($folder in $folders) { $lines += @("!/$folder/", "!/$folder/**") }
    }
    $lines += @('.obsidian/', '.trash/', '.DS_Store', 'Thumbs.db', '.gitignore.bak.*', $end)
    $lines += $userLines
    $candidate = ($lines -join "`n") + "`n"
    Write-Host "Vault: $VaultPath`nBranch: $Branch`nRemote: $RemoteUrl"
    Write-Host "Mode: $(if ($syncAll) { 'full vault' } else { "selected: $IncludeFolders" })`nManaged .gitignore candidate:`n$candidate"
    if ($DryRun) { Write-Host '[dry-run] Preflight passed. No files, index, refs or remotes changed.'; return }
    if (-not $exists) { $null = Invoke-Git @('init', '-b', $Branch) }
    if (Has-Staged) { throw 'Index changed during preflight; no files staged by this run' }
    if (@(Invoke-Git @('remote')) -notcontains 'origin') { $null = Invoke-Git @('remote', 'add', 'origin', $RemoteUrl) }
    $gitDir = Get-GitText @('rev-parse', '--absolute-git-dir')
    if (Test-Path -LiteralPath '.gitignore') { Copy-Item -LiteralPath '.gitignore' -Destination (Join-Path $gitDir "obsidian-gitignore.backup.$([Guid]::NewGuid())") }
    [IO.File]::WriteAllText((Join-Path $VaultPath '.gitignore'), $candidate, [Text.UTF8Encoding]::new($false))
    $null = Invoke-Git @('add', '--', '.gitignore')
    if ($syncAll) { $null = Invoke-Git @('add', '-A', '--', '.') } else { foreach ($folder in $folders) { $null = Invoke-Git @('add', '-A', '--', ":(literal)$folder") } }
    foreach ($path in ((Get-GitText @('diff', '--cached', '--name-only', '--no-renames', '-z')) -split "`0")) {
        if ($path -and -not (Test-Allowed $path)) { throw "Unexpected staged path: $path. No commit/push made; inspect the index manually" }
    }
    if (Has-Staged) { $null = Invoke-Git @('commit', '-m', $CommitMessage) } else { Write-Host 'Nothing new to commit.' }
    try { $null = Invoke-Git @('push', '-u', 'origin', $Branch) } catch { throw "Push failed. Local files and commit retained. Resolve the remote issue, then retry git push -u origin $Branch. $_" }
    Write-Host 'Done! Vault scope pushed successfully.'
} catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
} finally {
    Set-Location -LiteralPath $previousLocation.Path
    $env:GIT_OPTIONAL_LOCKS = $oldLocks
    [Console]::OutputEncoding = $oldConsoleEncoding
}
