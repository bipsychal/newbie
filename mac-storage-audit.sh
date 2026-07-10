#!/bin/bash
#
# mac-storage-audit.sh — read-only storage audit for macOS
#
# Shows where your disk space went and what is safe to clear.
# This script only READS. It never deletes, moves, or modifies anything.
# Suggested cleanup commands are printed at the end for you to run yourself.
#
# Usage:
#   bash mac-storage-audit.sh          # full audit (can take several minutes)
#   bash mac-storage-audit.sh --fast   # skip the slow whole-home file scans
#
# Tip: give Terminal "Full Disk Access" first (System Settings > Privacy &
# Security > Full Disk Access), otherwise Mail/Messages/Photos sizes may
# show as missing or too small. Permission errors are silently ignored.

FAST=0
[ "$1" = "--fast" ] && FAST=1

# ---------- helpers ----------------------------------------------------------

# Turn a kilobyte count into a human-readable size.
hr_kb() {
  awk -v k="$1" 'BEGIN {
    split("KB MB GB TB", u, " ");
    v = k; i = 1;
    while (v >= 1024 && i < 4) { v /= 1024; i++ }
    if (v >= 100 || i == 1) printf "%.0f %s", v, u[i];
    else printf "%.1f %s", v, u[i];
  }'
}

section() {
  printf '\n============================================================\n'
  printf ' %s\n' "$1"
  printf '============================================================\n'
}

# Print the size of a single path, if it exists.
report_path() {
  p="$1"; label="${2:-$1}"
  [ -e "$p" ] || return 0
  kb=$(du -sk "$p" 2>/dev/null | awk '{print $1}')
  [ -n "$kb" ] || return 0
  printf '%12s  %s\n' "$(hr_kb "$kb")" "$label"
}

# List the biggest immediate children of a directory.
list_children() {
  dir="$1"; topn="${2:-12}"
  [ -d "$dir" ] || return 0
  du -sk "$dir"/* "$dir"/.[!.]* 2>/dev/null | sort -rn | head -n "$topn" |
  while IFS=$(printf '\t') read -r kb path; do
    printf '%12s  %s\n' "$(hr_kb "$kb")" "$path"
  done
}

# ---------- 1. disk overview -------------------------------------------------

section "DISK OVERVIEW"
df -h / 2>/dev/null
[ -d /System/Volumes/Data ] && df -h /System/Volumes/Data 2>/dev/null | tail -n 1
echo
echo "Note: macOS often holds 'purgeable' space (snapshots, caches) that it"
echo "frees automatically when needed. Finder's 'available' number includes it."

# ---------- 2. Time Machine local snapshots ----------------------------------

section "TIME MACHINE LOCAL SNAPSHOTS (a very common cause of 'full' disks)"
if command -v tmutil >/dev/null 2>&1; then
  snaps=$(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple')
  tmutil listlocalsnapshots / 2>/dev/null
  echo
  echo "Local snapshots found: ${snaps:-0}. Each one pins deleted/changed files"
  echo "on disk. See the recommendations at the end for how to thin them."
else
  echo "tmutil not available (not macOS?)."
fi

# ---------- 3. home folder, top level ----------------------------------------

section "HOME FOLDER — LARGEST TOP-LEVEL ITEMS (~)"
echo "(scanning $HOME — this is the slow part, please wait...)"
du -xk -d 1 "$HOME" 2>/dev/null | sort -rn | head -n 20 |
while IFS=$(printf '\t') read -r kb path; do
  printf '%12s  %s\n' "$(hr_kb "$kb")" "$path"
done

# ---------- 4. the usual suspects --------------------------------------------

section "TRASH AND DOWNLOADS"
report_path "$HOME/.Trash"                       "Trash (~/.Trash)"
report_path "$HOME/Downloads"                    "Downloads"

section "CACHES AND LOGS"
report_path "$HOME/Library/Caches"               "User caches (~/Library/Caches)"
report_path "/Library/Caches"                    "System-wide caches (/Library/Caches)"
report_path "$HOME/Library/Logs"                 "User logs"
report_path "/Library/Logs"                      "System logs"
echo
echo "Biggest items inside ~/Library/Caches:"
list_children "$HOME/Library/Caches" 10

section "APP DATA (~/Library) — often where 'System Data' hides"
report_path "$HOME/Library/Application Support"  "Application Support"
report_path "$HOME/Library/Containers"           "Containers (sandboxed app data)"
report_path "$HOME/Library/Group Containers"     "Group Containers (e.g. Outlook data)"
report_path "$HOME/Library/Mail"                 "Apple Mail data"
report_path "$HOME/Library/Messages"             "iMessage history + attachments"
report_path "$HOME/Library/Mobile Documents"     "iCloud Drive (locally stored copies)"
report_path "$HOME/Library/CloudStorage"         "Cloud drives (Dropbox/GDrive/OneDrive local copies)"
echo
echo "Biggest items inside ~/Library/Application Support:"
list_children "$HOME/Library/Application Support" 10

section "iOS/iPadOS DEVICE BACKUPS"
bdir="$HOME/Library/Application Support/MobileSync/Backup"
if [ -d "$bdir" ]; then
  report_path "$bdir" "Device backups (MobileSync/Backup)"
  echo "Individual backups:"
  list_children "$bdir" 10
else
  echo "None found."
fi

section "PHOTOS / MEDIA LIBRARIES (for information — do NOT just delete these)"
for lib in "$HOME/Pictures"/*.photoslibrary "$HOME/Movies"/*.imovielibrary "$HOME/Music/Music"; do
  report_path "$lib"
done

# ---------- 5. developer clutter ----------------------------------------------

section "DEVELOPER TOOLS AND PACKAGE CACHES"
report_path "$HOME/Library/Developer/Xcode/DerivedData"        "Xcode DerivedData (safe to clear)"
report_path "$HOME/Library/Developer/Xcode/Archives"           "Xcode Archives (old app builds)"
report_path "$HOME/Library/Developer/Xcode/iOS DeviceSupport"  "Xcode iOS DeviceSupport (old versions safe)"
report_path "$HOME/Library/Developer/CoreSimulator"            "iOS Simulators"
report_path "$HOME/.npm"                                       "npm cache"
report_path "$HOME/Library/pnpm"                               "pnpm store"
report_path "$HOME/Library/Caches/Yarn"                        "Yarn cache"
report_path "$HOME/Library/Caches/pip"                         "pip cache"
report_path "$HOME/Library/Caches/CocoaPods"                   "CocoaPods cache"
report_path "$HOME/.gradle"                                    "Gradle caches"
report_path "$HOME/.m2"                                        "Maven repository"
report_path "$HOME/.cargo"                                     "Rust cargo cache"
report_path "$HOME/go/pkg/mod"                                 "Go module cache"
report_path "$HOME/.cache"                                     "~/.cache (misc tool caches)"
if command -v brew >/dev/null 2>&1; then
  report_path "$(brew --cache 2>/dev/null)" "Homebrew download cache"
fi

section "DOCKER"
draw="$HOME/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
if [ -e "$draw" ]; then
  report_path "$draw" "Docker Desktop disk image (Docker.raw)"
elif [ -d "$HOME/Library/Containers/com.docker.docker" ]; then
  report_path "$HOME/Library/Containers/com.docker.docker" "Docker Desktop data"
else
  echo "Docker Desktop not found."
fi
command -v docker >/dev/null 2>&1 && docker system df 2>/dev/null

# ---------- 6. slow whole-home scans ------------------------------------------

if [ "$FAST" -eq 0 ]; then
  section "node_modules FOLDERS (safe to delete for projects you're not working on)"
  nm_out=$(find "$HOME" -maxdepth 6 \( -path "$HOME/Library" -o -path "$HOME/.Trash" \) -prune \
                -o -type d -name node_modules -prune -print 2>/dev/null |
           while IFS= read -r nm; do du -sk "$nm" 2>/dev/null; done |
           sort -rn | head -n 15)
  if [ -n "$nm_out" ]; then
    printf '%s\n' "$nm_out" | while IFS=$(printf '\t') read -r kb path; do
      printf '%12s  %s\n' "$(hr_kb "$kb")" "$path"
    done
    echo "(Reinstall later with 'npm install' — deleting these loses nothing.)"
  else
    echo "None found."
  fi

  section "LARGEST INDIVIDUAL FILES (> 1 GB in your home folder)"
  big_out=$(find "$HOME" -type f -size +1G \
                 -not -path "*/Library/CloudStorage/*" \
                 -not -path "*/.Trash/*" -print0 2>/dev/null |
            xargs -0 -r du -k 2>/dev/null | sort -rn | head -n 20)
  if [ -n "$big_out" ]; then
    printf '%s\n' "$big_out" | while IFS=$(printf '\t') read -r kb path; do
      printf '%12s  %s\n' "$(hr_kb "$kb")" "$path"
    done
  else
    echo "None found."
  fi
else
  section "SKIPPED (--fast)"
  echo "node_modules and largest-file scans skipped."
fi

# ---------- 7. recommendations -------------------------------------------------

section "WHAT IS SAFE TO CLEAR (commands for you to run — nothing was deleted)"
cat <<'EOF'
SAFE — reclaim with no real downside:
  * Empty the Trash (Finder > Empty Trash), or:      rm -rf ~/.Trash/*
  * Xcode build cache:                               rm -rf ~/Library/Developer/Xcode/DerivedData/*
  * Old Xcode device support (keep newest version):  open ~/Library/Developer/Xcode/iOS\ DeviceSupport
  * Broken/old iOS simulators:                       xcrun simctl delete unavailable
  * Homebrew leftovers:                              brew cleanup --prune=all
  * npm / pip / yarn caches:                         npm cache clean --force ; pip cache purge
  * Time Machine local snapshots (frees purgeable):  sudo tmutil thinlocalsnapshots / 999999999999 4
  * node_modules of projects you're done with        (rm -rf that folder; 'npm install' restores it)

REVIEW FIRST — safe if you no longer need the contents:
  * ~/Downloads — sort by size in Finder and delete what you don't need
  * Old iPhone/iPad backups: Finder > (your device) > Manage Backups, or delete
    old folders inside ~/Library/Application Support/MobileSync/Backup
  * Docker: 'docker system prune' removes stopped containers and unused images
  * Big app data under ~/Library/Application Support (Slack/Teams/Spotify caches):
    prefer clearing cache from inside the app, or delete only 'Cache' subfolders
  * ~/Library/Caches/<app> for apps you recognize — apps rebuild these, but
    don't wipe the whole Caches folder blindly

DO NOT DELETE:
  * Photos/iMovie/Music libraries (use the app to remove items instead)
  * Anything in /System, /private/var/db, or ~/Library you can't identify
  * ~/Library/Mail or ~/Library/Messages (manage from inside Mail/Messages)

Also check: System Settings > General > Storage for Apple's built-in
recommendations (Optimize Storage, Empty Trash automatically, etc.).
EOF

echo
echo "Audit complete. Nothing was modified."
