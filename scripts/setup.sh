#!/usr/bin/env bash
# Sync the verified vault scope. Requires Bash 3.2+ and Git.
set -euo pipefail
export GIT_OPTIONAL_LOCKS=0
VAULT_PATH='' REMOTE_URL='' INCLUDE_FOLDERS='' BRANCH='' COMMIT_MSG='sync: update Obsidian notes'
DRY_RUN=false SYNC_ALL=false INCLUDE_SET=false
FOLDERS=()
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --vault|--remote|--include|--branch|--message)
      [[ $# -ge 2 && -n "$2" ]] || die "$1 requires a value"
      case "$1" in
        --vault) VAULT_PATH=$2;; --remote) REMOTE_URL=$2;;
        --include) INCLUDE_FOLDERS=$2; INCLUDE_SET=true;;
        --branch) BRANCH=$2;; --message) COMMIT_MSG=$2;;
      esac; shift 2;;
    --all) SYNC_ALL=true; shift;; --dry-run) DRY_RUN=true; shift;;
    *) die "Unknown option: $1";;
  esac
done
[[ -n "$VAULT_PATH" && -n "$REMOTE_URL" ]] || die '--vault and --remote are required'
[[ "$SYNC_ALL" != "$INCLUDE_SET" ]] || die 'Choose exactly one of --all or --include'
command -v git >/dev/null || die 'git is required'
[[ -d "$VAULT_PATH" ]] || die "Vault directory not found: $VAULT_PATH"
cd -- "$VAULT_PATH"; VAULT_PATH=$(pwd -P)
[[ ! -L .gitignore && ( ! -e .gitignore || -f .gitignore ) ]] || die '.gitignore must be an ordinary file'
[[ -z "$BRANCH" ]] || git check-ref-format --branch "$BRANCH" >/dev/null || die 'Invalid branch'
# No Git command below may update the index/config/refs until all preflight checks pass.
EXISTING=false
if TOP=$(git rev-parse --show-toplevel 2>/dev/null); then
  [[ "$TOP" == "$VAULT_PATH" ]] || die 'Vault is inside a parent repository; select the actual Git root'
  EXISTING=true
  CURRENT_BRANCH=$(git symbolic-ref --quiet --short HEAD) || die 'Detached HEAD; check out the intended branch first'
  [[ -z "$BRANCH" || "$BRANCH" == "$CURRENT_BRANCH" ]] || die 'Explicit branch conflicts with the current branch; no refs changed'
  BRANCH=$CURRENT_BRANCH
  git diff --cached --quiet || die 'Pre-staged changes found; commit or unstage them yourself before syncing'
  if git remote | grep -qx origin; then
    [[ "$(git remote get-url --all origin)" == "$REMOTE_URL" && "$(git remote get-url --push --all origin)" == "$REMOTE_URL" ]] || die 'Existing origin differs from --remote; no remote changed'
  fi
else
  [[ ! -e .git ]] || die 'Invalid Git metadata in vault'
  BRANCH=${BRANCH:-main}
fi
if [[ "$SYNC_ALL" == false ]]; then
  [[ "$INCLUDE_FOLDERS" != ,* && "$INCLUDE_FOLDERS" != *, && "$INCLUDE_FOLDERS" != *,,* ]] || die 'Empty selected path'
  IFS=',' read -r -a FOLDERS <<< "$INCLUDE_FOLDERS"
  for i in "${!FOLDERS[@]}"; do
    folder=${FOLDERS[$i]}
    # Preserve spaces. Paths are literal, relative directory names, never pathspecs/globs.
    case "$folder" in ''|/*|.|..|../*|*/../*|*/..|./*|*/./*|*/.|*//*|*\\*|*':'*|*'['*|*']'*|*'*'*|*'?'*|*'!'*|*'#'*|*$'\n'*|*$'\r'*) die "Unsafe selected path: $folder";; esac
    folder=${folder%/}; FOLDERS[$i]=$folder
    [[ -d "$folder" ]] || die "Directory not found: $folder"
    resolved=$(cd -- "$folder" && pwd -P)
    [[ "$resolved" == "$VAULT_PATH/"* && "$resolved" == "$VAULT_PATH/$folder" ]] || die "Selected directory crosses a symlink: $folder"
    while IFS= read -r -d '' link; do
      [[ ! -d "$link" ]] || die "Directory symlink inside selected scope: $link"
    done < <(find "$folder" -type l -print0)
  done
fi
allowed() {
  local path=$1 folder
  [[ "$path" == .gitignore ]] && return 0
  case "/$path/" in */.obsidian/*|*/.trash/*|*/.DS_Store/*|*/Thumbs.db/*|*/.gitignore.bak.*/*) return 1;; esac
  if [[ "$SYNC_ALL" == false ]]; then
    local matched=false
    for folder in "${FOLDERS[@]}"; do [[ "$path" == "$folder/"* ]] && matched=true; done
    [[ "$matched" == true ]] || return 1
  fi
  # Existing user exclusions also apply to tracked/reachable files, without ignoring their tracked status.
  if [[ "$EXISTING" == true ]]; then
    local ignore_status=0
    git check-ignore --no-index -q -- "$path" || ignore_status=$?
    case "$ignore_status" in 0) return 1;; 1) :;; *) die 'Cannot inspect ignore rules';; esac
  fi
  return 0
}
if [[ "$EXISTING" == true ]] && git rev-parse --verify HEAD >/dev/null 2>&1; then
  # Every tree reachable from the pushed branch matters, including files deleted at HEAD.
  git rev-list HEAD | while IFS= read -r commit; do
    git ls-tree -r --name-only -z "$commit" | while IFS= read -r -d '' path; do
      allowed "$path" || die "Reachable history contains excluded path: $path. Resolve scope/history manually; nothing was changed"
    done
  done
fi
# Candidate ignore starts with managed rules; original user rules remain last and retain precedence.
BEGIN='# BEGIN obsidian-git-sync managed scope'
END='# END obsidian-git-sync managed scope'
USER_IGNORE=''
if [[ -f .gitignore ]]; then
  awk -v b="$BEGIN" -v e="$END" '$0==b {if(inside || seen) exit 1; inside=1;seen=1} $0==e {if(!inside)exit 1;inside=0} END {if(inside)exit 1}' .gitignore || die 'Malformed managed ignore block; repair it manually'
  USER_IGNORE=$(awk -v b="$BEGIN" -v e="$END" '$0==b {skip=1;next} $0==e {skip=0;next} !skip {print}' .gitignore)
fi
build_ignore() {
  printf '%s\n' "$BEGIN"
  if [[ "$SYNC_ALL" == false ]]; then
    printf '%s\n' '/*' '!/.gitignore'
    # Emit all parent openings first, shallowest first; preserve internal spaces.
    while IFS= read -r parent; do
      [[ -z "$parent" ]] || printf '!/%s/\n/%s/*\n' "$parent" "$parent"
    done < <(printf '%s\n' "${FOLDERS[@]}" | awk -F/ '{p=""; for(i=1;i<NF;i++){p=p (i>1?"/":"") $i; print p}}' | sort -u)
    for folder in "${FOLDERS[@]}"; do printf '!/%s/\n!/%s/**\n' "$folder" "$folder"; done
  fi
  printf '%s\n' '.obsidian/' '.trash/' '.DS_Store' 'Thumbs.db' '.gitignore.bak.*' "$END"
  [[ -z "$USER_IGNORE" ]] || printf '%s\n' "$USER_IGNORE"
}
CANDIDATE=$(build_ignore)
printf 'Vault: %s\nBranch: %s\nMode: ' "$VAULT_PATH" "$BRANCH"
if [[ "$SYNC_ALL" == true ]]; then printf 'full vault\n'; else printf 'selected: %s\n' "$INCLUDE_FOLDERS"; fi
printf 'Remote: %s\nManaged .gitignore candidate:\n%s\n' "$REMOTE_URL" "$CANDIDATE"
if [[ "$DRY_RUN" == true ]]; then printf '[dry-run] Preflight passed. No files, index, refs or remotes changed.\n'; exit 0; fi
if [[ "$EXISTING" == false ]]; then git init -b "$BRANCH"; fi
git diff --cached --quiet || die 'Index changed during preflight; no files staged by this run'
if ! git remote | grep -qx origin; then git remote add origin "$REMOTE_URL"; fi
GIT_DIR=$(git rev-parse --absolute-git-dir)
if [[ -f .gitignore ]]; then cp .gitignore "$(mktemp "$GIT_DIR/obsidian-gitignore.backup.XXXXXX")"; fi
printf '%s\n' "$CANDIDATE" > .gitignore
git add -- .gitignore
if [[ "$SYNC_ALL" == true ]]; then git add -A -- .; else
  for folder in "${FOLDERS[@]}"; do git add -A -- ":(literal)$folder"; done
fi
# Validate what Git really staged, including deletions, before creating any commit.
while IFS= read -r -d '' path; do
  allowed "$path" || die "Unexpected staged path: $path. No commit or push made; inspect the index manually"
done < <(git diff --cached --name-only --no-renames -z)
if git diff --cached --quiet; then printf 'Nothing new to commit.\n'; else git commit -m "$COMMIT_MSG"; fi
if ! git push -u origin "$BRANCH"; then
  die "Push failed. Local files and commit retained. Resolve the remote issue, then retry git push -u origin $BRANCH"
fi
printf 'Done! Vault scope pushed successfully.\n'
