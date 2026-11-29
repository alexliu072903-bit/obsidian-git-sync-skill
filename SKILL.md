---
name: obsidian-git-sync
description: Automates syncing an Obsidian vault to GitHub on Windows or macOS. Supports two sync modes on both platforms — full vault or selected folders only. Initializes git, creates an Obsidian-specific .gitignore, connects to a GitHub remote, and pushes notes. Use when user wants to sync, backup, or push their Obsidian vault to GitHub, or mentions "obsidian git", "obsidian github", "sync obsidian", "备份obsidian", "同步obsidian到github", "only sync some folders", "sync specific folders".
---

# Obsidian Git Sync

Both Windows and macOS support the same two sync modes:

| Mode | When to use |
|---|---|
| **Full vault** | Sync all notes (`.obsidian` internals excluded) |
| **Selected folders** | Sync only specified folders (allowlist — everything else is ignored) |

---

## Step 1 — Collect info

If the user hasn't provided all required info, ask:

> 请告诉我：
> 1. 你的 Obsidian vault 路径
>    - macOS 示例：`/Users/yourname/Documents/MyVault`
>    - Windows 示例：`D:\ob\Obsidian Vault`
> 2. 你在 GitHub 上创建的空仓库地址（例如 `https://github.com/yourname/obsidian.git`）
> 3. 同步模式：**全部文件夹** 还是 **指定文件夹**？
>    - 如果选指定文件夹，请告诉我文件夹名称（逗号分隔，例如 `SKILL,daily`）
>
> 如果还没有 GitHub 仓库，请先去 [github.com/new](https://github.com/new) 创建一个（选 Private，**不要**勾选 Add README）。

---

## Step 2 — Run setup script

`<skill-dir>` is the directory this skill is installed in, for example `~/.claude/skills/obsidian-git-sync` for Claude Code or `~/.codex/skills/obsidian-git-sync` for Codex.

### macOS — Full vault

```bash
<skill-dir>/scripts/setup.sh \
  --vault "/Users/yourname/Documents/MyVault" \
  --remote "https://github.com/user/obsidian.git" \
  --all
```

### macOS — Selected folders

```bash
<skill-dir>/scripts/setup.sh \
  --vault "/Users/yourname/Documents/MyVault" \
  --remote "https://github.com/user/obsidian.git" \
  --include "SKILL,daily"
```

Use `--dry-run` to preview before committing:

```bash
<skill-dir>/scripts/setup.sh \
  --vault "/Users/yourname/Documents/MyVault" \
  --remote "https://github.com/user/obsidian.git" \
  --include "SKILL,daily" \
  --dry-run
```

### Windows — Full vault

```powershell
& "<skill-dir>\scripts\setup.ps1" `
  -VaultPath "D:\ob\Obsidian Vault" `
  -RemoteUrl "https://github.com/user/obsidian.git"
```

### Windows — Selected folders

```powershell
& "<skill-dir>\scripts\setup.ps1" `
  -VaultPath "D:\ob\Obsidian Vault" `
  -RemoteUrl "https://github.com/user/obsidian.git" `
  -IncludeFolders "SKILL,daily"
```

Dry run:

```powershell
& "<skill-dir>\scripts\setup.ps1" `
  -VaultPath "D:\ob\Obsidian Vault" `
  -RemoteUrl "https://github.com/user/obsidian.git" `
  -IncludeFolders "SKILL,daily" `
  -DryRun
```

---

## Step 3 — Verify success

**macOS:**
```bash
git -C "<VaultPath>" log --oneline -3
git -C "<VaultPath>" remote -v
```

**Windows:**
```powershell
cd "<VaultPath>"; git log --oneline -3; git remote -v
```

---

## Step 4 — Guide plugin settings

Open Obsidian → Settings → Git → Automatic:

| Setting | Recommended value |
|---|---|
| Auto commit-and-sync interval (minutes) | `30` |
| Auto pull interval (minutes) | `30` |

---

## Safety and recovery contract

Run a dry run first using the same requested mode. Treat only push exit 0 as synchronization success; a local commit alone does not establish backup.

The scripts preserve existing branch/refs and origin. New repos default to main; an explicit branch conflicting with the current branch is refused. Worktree Git metadata is supported. Parent repositories, detached HEAD, pre-staged changes, unsafe selected paths and unexpected origins are refused before the first write.

Both modes exclude the whole `.obsidian/`, `.trash/` and system files. Existing tracked/reachable excluded paths cause refusal. Selected mode audits all reachable history on the pushed branch, including outsiders later deleted; never claim a new ignore rule cleans history. Do not rewrite history or create an export automatically. Ask the user to resolve the conflict or explicitly authorize a separate repository.

Managed ignore patterns are placed before preserved user rules. Backups live in Git metadata. Selected mode stages only literal selected directories and `.gitignore`, then verifies the actual staged set. Spaces and nested folders work; commas separate entries. Directory links, traversal and wildcard names are unsupported.

Push failure retains the local commit: resolve the remote problem, then retry `git push -u origin <current-branch>`. Other errors after mutation may leave this run's index/config changes; inspect `git status` and report the failed stage. Do not reset user data automatically.

The auto-sync plugin is optional and has independent staging behavior. Explain scope/history implications before suggesting it; this script never configures auto-sync. Review the platform CI result before claiming Windows verification.
