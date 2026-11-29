# Obsidian Git Sync

![Folders, notes and a remote repository connected by a narrow bridge](docs/assets/cover.webp)

**English | [中文](README.zh-CN.md)**

A skill that syncs your Obsidian vault to GitHub from one sentence to your agent. You decide first which folders may leave your machine.

It works with Claude Code, Codex, and any agent that loads a `SKILL.md`, on Windows and macOS.

## What you say

> Sync my Obsidian vault to GitHub.

or, to share only some folders:

> Sync only my SKILL and daily folders to GitHub.

The agent asks for three things: the vault path, the URL of an empty GitHub repository, and the mode (the whole vault, or selected folders). Then it runs the script for your platform.

## Two modes, on both platforms

| Mode | What it does | Use it when |
| --- | --- | --- |
| Full vault | Syncs every note. Obsidian internals and OS files are ignored | You want a complete private backup |
| Selected folders | Stages only named folders; managed ignore rules keep other folders excluded | You want to control exactly what leaves your machine |

In both modes `.obsidian` settings are not included by default.

## Install

Clone the repository into your agent's skills directory.

Claude Code on macOS:

```bash
git clone https://github.com/alexliu072903-bit/obsidian-git-sync-skill ~/.claude/skills/obsidian-git-sync
```

Codex on macOS:

```bash
git clone https://github.com/alexliu072903-bit/obsidian-git-sync-skill ~/.codex/skills/obsidian-git-sync
```

On Windows, clone into `%USERPROFILE%\.claude\skills\obsidian-git-sync` or `%USERPROFILE%\.codex\skills\obsidian-git-sync` in the same way.

## Requirements

- `git`. On macOS it comes with the Xcode command line tools.
- A GitHub account and an **empty** repository. Choose Private and do not add a README.
- For automatic syncing after the first push, the [Obsidian Git plugin](https://github.com/Vinzent03/obsidian-git).

## Run it yourself

You do not need an agent. Both scripts take the same information.

macOS, selected folders, previewing first:

```bash
~/.claude/skills/obsidian-git-sync/scripts/setup.sh \
  --vault "/Users/you/Documents/MyVault" \
  --remote "https://github.com/you/obsidian-notes.git" \
  --include "SKILL,daily" \
  --dry-run
```

Windows, full vault:

```powershell
& "$env:USERPROFILE\.claude\skills\obsidian-git-sync\scripts\setup.ps1" `
  -VaultPath "D:\ob\Obsidian Vault" `
  -RemoteUrl "https://github.com/you/obsidian-notes.git"
```

| Option (macOS) | Option (Windows) | Meaning |
| --- | --- | --- |
| `--vault` | `-VaultPath` | Path to the vault (required) |
| `--remote` | `-RemoteUrl` | GitHub remote URL (required) |
| `--all` | leave `-IncludeFolders` empty | Sync the whole vault |
| `--include A,B` | `-IncludeFolders "A,B"` | Sync only these folders. Cannot be combined with `--all` |
| `--branch` | `-Branch` | New repo: `main` unless explicit. Existing repo: preserve current branch; conflicting explicit name is refused |
| `--message` | `-CommitMessage` | Commit message |
| `--dry-run` | `-DryRun` | Show what would change without changing anything |

## Safety defaults

- Read-only preflight comes before the plan. `--dry-run` / `-DryRun` changes no files, index, refs or remotes.
- The vault must be its own Git root (worktree `.git` files supported), never a child of a parent repo. Pre-staged input, detached HEAD, a foreign origin or an explicit branch conflict is refused before the first write.
- Both modes exclude the entire `.obsidian/`, `.trash/` and OS files. Tracked or reachable excluded files cause refusal: ignore rules cannot remove history. Files and history are never deleted or rewritten.
- Selected mode checks **every tree reachable from the pushed branch**, including outsiders deleted at HEAD. Resolve history manually or choose a separate repository; changing ignore rules does not clean history.
- User `.gitignore` rules remain after the managed block, preserving rules such as `*.secret`. Ignore backups stay inside Git metadata. Only selected directories plus `.gitignore` are staged, and the actual staged set is checked before commit.
- Spaces and nested directories such as `Research Notes/Week 1` are supported. Empty entries, traversal, wildcard paths and directory links are refused. Commas separate paths; names containing commas are unsupported.
- Success requires push exit 0. Failed pushes keep the local commit for retry; no automatic history rollback. Other failures after the first write may retain this run's staging/configuration; inspect Git status after the error.
- Selected ignore rules help later use, but automatic plugins have their own staging behavior. Check their scope and reachable history before enabling automation.

## Automatic sync after the first push

In Obsidian open Settings, then Git, then Automatic:

| Setting | Recommended |
| --- | --- |
| Auto commit-and-sync interval (minutes) | `30` |
| Auto pull interval (minutes) | `30` |

## Validation

`bash tests/test-sync.sh` uses real Git, temporary vaults and local bare remotes. Windows runs `pwsh -File tests/test-sync.ps1` for native Git exit codes and paths. CI defines macOS and Windows jobs; local macOS success does not establish Windows success. No real GitHub, user vault or automatic plugin is exercised. Linux is not officially supported.

## License

MIT
