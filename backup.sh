#!/usr/bin/env bash

readonly LOG_TAG="IT1510"
BACKUP_LOG=""
BACKUP_START=""
RSYNC_OUTPUT=""

error() {
  local message=$1
  printf '%s\n' "$message" >&2
  logger -i -t "$LOG_TAG" -p err "$message"
}

usage() {
  error "Usage: $0 <remote-source> [local-backup-directory]"
}

if (($# < 1 || $# > 2)); then
  usage
  exit 2
fi

REMOTE_SOURCE=$1
if [[ -z "$REMOTE_SOURCE" ]]; then
  usage
  exit 2
fi

BACKUP_ROOT=${2:-"$HOME/backup/it1510/"}

for command_name in cat cp date id mkdir mktemp mv rm rsync ssh; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    error "Error: required command not found: $command_name"
    exit 1
  fi
done

if ! mkdir -p -- "$BACKUP_ROOT"; then
  error "Error: could not create backup directory: $BACKUP_ROOT"
  exit 1
fi
BACKUP_ROOT=$(cd -- "$BACKUP_ROOT" && pwd -P)
if [[ "$BACKUP_ROOT" == "/" ]]; then
  error "Error: the filesystem root cannot be used as the backup directory."
  exit 2
fi
if [[ ! -w "$BACKUP_ROOT" ]]; then
  error "Error: backup directory is not writable: $BACKUP_ROOT"
  exit 1
fi

logger -i -t "$LOG_TAG" -p info "Starting backup service."

finish_backup() {
  local status=$?
  trap - EXIT

  if [[ -n "$RSYNC_OUTPUT" && -f "$RSYNC_OUTPUT" ]]; then
    if ! rm -f -- "$RSYNC_OUTPUT"; then
      error "Error: could not remove temporary rsync output: $RSYNC_OUTPUT"
      status=1
    fi
  fi

  if ((status == 0)); then
    logger -i -t "$LOG_TAG" -p info "Backup complete."
  else
    msg="Backup failed (exit status ${status})."
    error "Error: $msg"
  fi

  exit "$status"
}
trap finish_backup EXIT

REMOTE_HOST=${REMOTE_SOURCE%%:*}
if [[ "$REMOTE_HOST" == *@* ]]; then
  REMOTE_TARGET=$REMOTE_HOST
else
  REMOTE_TARGET="${SUDO_USER:-$(id -un)}@$REMOTE_HOST"
  REMOTE_SOURCE="$REMOTE_TARGET:${REMOTE_SOURCE#*:}"
fi

if ! ssh -o BatchMode=yes -o ConnectTimeout=5 \
  -o PreferredAuthentications=publickey \
  -o PasswordAuthentication=no \
  -o KbdInteractiveAuthentication=no \
  "$REMOTE_TARGET" true; then
  error "Non-interactive SSH login to the remote host failed: add your public key to the remote's authorized_keys file"
  exit 1
fi

rm -rf -- "$BACKUP_ROOT/backup9"
for ((i = 8; i >= 0; i--)); do
  if [[ -e "$BACKUP_ROOT/backup$i" || -L "$BACKUP_ROOT/backup$i" ]]; then
    mv -- "$BACKUP_ROOT/backup$i" "$BACKUP_ROOT/backup$((i + 1))"
  fi
done

if [[ -d "$BACKUP_ROOT/backup1" ]]; then
  cp -al -- "$BACKUP_ROOT/backup1/." "$BACKUP_ROOT/backup0/"
else
  mkdir -- "$BACKUP_ROOT/backup0"
fi

BACKUP_LOG="$BACKUP_ROOT/backup0/backup.log"
RSYNC_OUTPUT=$(mktemp "$BACKUP_ROOT/.rsync-output.XXXXXX")
BACKUP_START=$(date +%FT%T)

if rsync -av --delete -e ssh \
  "$REMOTE_SOURCE" "$BACKUP_ROOT/backup0/" > "$RSYNC_OUTPUT" 2>&1; then
  RSYNC_STATUS=0
else
  RSYNC_STATUS=$?
fi

{
  printf 'Started: %s\n' "$BACKUP_START"
  cat -- "$RSYNC_OUTPUT"
  printf 'Finished: %s\n' "$(date +%FT%T)"
} > "$BACKUP_LOG"

exit "$RSYNC_STATUS"