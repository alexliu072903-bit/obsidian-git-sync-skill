# Obsidian Git Sync

![Folders, notes and a remote repository connected by a narrow bridge](docs/assets/cover.webp)

**[English](README.md) | 中文**

一个 skill：对 Agent 说一句话，就能把 Obsidian vault 同步到 GitHub。上传之前，由你先决定哪些文件夹可以离开你的电脑。

支持 Claude Code、Codex，以及任何能加载 `SKILL.md` 的 Agent，适用于 Windows 和 macOS。

## 你只需要说

> 帮我把 Obsidian vault 同步到 GitHub。

或者只分享一部分文件夹：

> 只把我的 SKILL 和 daily 文件夹同步到 GitHub。

Agent 会向你要三样东西：vault 路径、一个空的 GitHub 仓库地址，以及模式（整个 vault，还是指定文件夹）。然后按你的平台运行对应的脚本。

## 两种模式，两个平台都支持

| 模式 | 做什么 | 什么时候用 |
| --- | --- | --- |
| 全量 | 同步所有笔记，忽略 Obsidian 内部文件和系统文件 | 想要一份完整的私有备份 |
| 指定文件夹 | 只暂存指定文件夹，管理的忽略规则排除其他文件夹 | 想精确控制什么能离开你的电脑 |

两种模式默认都不包含 `.obsidian` 里的设置。

## 安装

把仓库克隆到你的 Agent 的 skills 目录。

macOS 上的 Claude Code：

```bash
git clone https://github.com/alexliu072903-bit/obsidian-git-sync-skill ~/.claude/skills/obsidian-git-sync
```

macOS 上的 Codex：

```bash
git clone https://github.com/alexliu072903-bit/obsidian-git-sync-skill ~/.codex/skills/obsidian-git-sync
```

Windows 上，同样克隆到 `%USERPROFILE%\.claude\skills\obsidian-git-sync` 或 `%USERPROFILE%\.codex\skills\obsidian-git-sync`。

## 前提条件

- `git`。macOS 上随 Xcode 命令行工具安装。
- 一个 GitHub 账号和一个**空的**仓库。选择 Private，不要勾选 Add README。
- 首次推送之后如果想自动同步，需要 [Obsidian Git 插件](https://github.com/Vinzent03/obsidian-git)。

## 自己运行

不用 Agent 也可以，两个脚本需要的信息相同。

macOS，指定文件夹，先预览：

```bash
~/.claude/skills/obsidian-git-sync/scripts/setup.sh \
  --vault "/Users/you/Documents/MyVault" \
  --remote "https://github.com/you/obsidian-notes.git" \
  --include "SKILL,daily" \
  --dry-run
```

Windows，全量：

```powershell
& "$env:USERPROFILE\.claude\skills\obsidian-git-sync\scripts\setup.ps1" `
  -VaultPath "D:\ob\Obsidian Vault" `
  -RemoteUrl "https://github.com/you/obsidian-notes.git"
```

| 选项（macOS） | 选项（Windows） | 含义 |
| --- | --- | --- |
| `--vault` | `-VaultPath` | vault 路径（必填） |
| `--remote` | `-RemoteUrl` | GitHub 远端地址（必填） |
| `--all` | 不填 `-IncludeFolders` | 同步整个 vault |
| `--include A,B` | `-IncludeFolders "A,B"` | 只同步这些文件夹，不能和 `--all` 同时使用 |
| `--branch` | `-Branch` | 新仓库默认 `main`；已有仓库保留当前分支，显式冲突时拒绝 |
| `--message` | `-CommitMessage` | 提交信息 |
| `--dry-run` | `-DryRun` | 只显示会发生什么，不做任何改动 |

## 安全默认值

- 先只读检查，再显示计划；`--dry-run` / `-DryRun` 不改文件、index、分支和远端。
- 只接受 vault 自身的 Git root（支持 worktree 的 `.git` 文件）；不借用父仓库。已有暂存内容、detached HEAD、origin 或显式分支冲突都会在首次写入前拒绝。
- 两种模式都排除整个 `.obsidian/`、`.trash/` 和系统文件。已跟踪或当前分支可达历史中有被排除文件时拒绝：ignore 不能清除历史。脚本不删除文件或改写历史。
- 指定目录模式检查当前分支的全部可达历史，不只检查 HEAD。历史曾包含范围外文件，即使后来删除也拒绝。请手动解决历史或选择独立仓库，不要用新 ignore 规则当作清理历史。
- 原 `.gitignore` 规则保留在管理区块之后，`*.secret` 等规则保持有效。备份保存在 Git 元数据内，不会被暂存。仅暂存指定目录和必要的 `.gitignore`，提交前检查实际 staged set。
- 路径保留空格、支持 `Research Notes/Week 1`。不接受空项、越界、通配符或目录链接。逗号为分隔符；不支持名称中含逗号的目录。
- 仅 push 退出码为 0 才报告成功。push 失败保留本地提交，修复远端问题后重试；不会自动回滚历史。首次写入后的其他失败可能留下本次暂存或配置，错误提示后请检查 Git 状态。
- 指定目录 ignore 便于后续使用，但自动同步插件有自己的行为；自动化前确认其暂存范围和历史。

## 首次推送之后的自动同步

在 Obsidian 里打开 设置，然后是 Git，然后是 Automatic：

| 设置 | 建议值 |
| --- | --- |
| 自动提交并同步的间隔（分钟） | `30` |
| 自动拉取的间隔（分钟） | `30` |

## 验证

`bash tests/test-sync.sh` 使用真实 Git、临时 vault 和本地 bare remote。Windows 用 `pwsh -File tests/test-sync.ps1` 验证原生 Git 退出码与路径处理。仓库提供 macOS / Windows CI；本地 macOS 通过不代表 Windows 已通过，结果以对应 CI 为准。未连接真实 GitHub、用户 vault 或自动同步插件。Linux 非正式支持。

## License

MIT
