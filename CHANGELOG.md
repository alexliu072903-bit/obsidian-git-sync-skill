# Changelog

## Unreleased

- Preserve existing Git roots, branches, origins, user ignore rules and staged input; refuse unsafe preflight before writes.
- Audit the pushed branch’s reachable history against scope and exclusions, including deleted outsiders.
- Stage literal selected folders, validate actual staged paths, exclude all Obsidian internals and keep ignore backups out of commits.
- Report push failure honestly and retain local commits for retry.
- Add macOS Bash and Windows PowerShell fixture jobs; Windows results require the Windows CI run.
- Refresh bilingual guidance and add the project cover. Existing Codex and generic SKILL.md entry points are retained.
