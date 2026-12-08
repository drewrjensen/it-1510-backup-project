#!/bin/bash

# Example execution:
#  ./backup.sh user@localhost:/home/user/important_files
#  Default backup target location is ~/backup/it1510/
#
# Keeps backup0 (newest) .. backup9 (oldest). Each backup is a hard-linked
# clone of the previous one, so only changed files use additional space.

readonly LOG_TAG="IT1510"
readonly MAX_BACKUP_INDEX=9   # backup0 .. backup9 = 10 backups

# SSH options shared by the pre-check and rsync (never prompt under cron)
readonly SSH_OPTS=(
  -o BatchMode=yes
  -o ConnectTimeout=5
  -o PreferredAuthentications=publickey
  -o PasswordAuthentication=no
  -o KbdInteractiveAuthentication=no
)

BACKUP_LOG=""
BACKUP_START=""
RSYNC_OUTPUT=""

# Function to log error messages to stderr and syslog
error() {
  local message=$1
  printf '%s\n' "$message" >&2
  logger -i -t "$LOG_TAG" -p err "$message"
}

# Function to display usage information
usage() {
  error "Usage: $0 <[user@]host:/remote/path> [local-backup-directory]"
}

# Check the number of arguments, and display usage information if incorrect
if (($# < 1 || $# > 2)); then
  usage
  exit 2
fi

# Check that the source looks like host:/path
REMOTE_SOURCE=$1
if [[ "$REMOTE_SOURCE" != *:* || -z "${REMOTE_SOURCE#*:}" || -z "${REMOTE_SOURCE%%:*}" ]]; then
  usage
  exit 2
fi

# Set the backup root directory, defaulting to $HOME/backup/it1510/ if not provided
BACKUP_ROOT=${2:-"$HOME/backup/it1510/"}

# Check for required commands
for command_name in cat cp date id logger mkdir mktemp mv rm rsync ssh touch; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    error "Error: required command not found: $command_name"
    exit 1
  fi
done

# Check if the backup root directory exists, creating it if necessary
if ! mkdir -p -- "$BACKUP_ROOT"; then
  error "Error: could not create backup directory: $BACKUP_ROOT"
  exit 1
fi
BACKUP_ROOT=$(cd -- "$BACKUP_ROOT" && pwd -P)

# Fail if the backup root directory is the filesystem root
if [[ "$BACKUP_ROOT" == "/" ]]; then
  error "Error: the filesystem root cannot be used as the backup directory."
  exit 2
fi

# Check if the backup root directory is writable
if [[ ! -w "$BACKUP_ROOT" ]]; then
  error "Error: backup directory is not writable: $BACKUP_ROOT"
  exit 1
fi

# Log the start of the backup service
logger -i -t "$LOG_TAG" -p info "Starting backup service."

# Function to handle cleanup and logging on exit
finish_backup() {
  local status=$?
  trap - EXIT

  # Remove the temporary rsync output file if it exists
  if [[ -n "$RSYNC_OUTPUT" && -f "$RSYNC_OUTPUT" ]]; then
    if ! rm -f -- "$RSYNC_OUTPUT"; then
      error "Error: could not remove temporary rsync output: $RSYNC_OUTPUT"
      status=1
    fi
  fi

  # Log the completion status of the backup
  if ((status == 0)); then
    logger -i -t "$LOG_TAG" -p info "Backup complete (successful)."
  else
    error "Backup failed (unsuccessful, exit status ${status})."
  fi

  exit "$status"
}

# Set up a trap to call finish_backup on script exit
trap finish_backup EXIT

# Extract the remote host from the provided remote source; add a user if missing
REMOTE_HOST=${REMOTE_SOURCE%%:*}
if [[ "$REMOTE_HOST" == *@* ]]; then
  REMOTE_TARGET=$REMOTE_HOST
else
  REMOTE_TARGET="${SUDO_USER:-$(id -un)}@$REMOTE_HOST"
  REMOTE_SOURCE="$REMOTE_TARGET:${REMOTE_SOURCE#*:}"
fi

# Check if non-interactive SSH login to the remote host is possible
if ! ssh "${SSH_OPTS[@]}" "$REMOTE_TARGET" true; then
  error "Non-interactive SSH login to the remote host failed: add your public key to the remote's authorized_keys file"
  exit 1
fi

# Rotate backups: remove the oldest backup and shift the others up by one
if ! rm -rf -- "$BACKUP_ROOT/backup$MAX_BACKUP_INDEX"; then
  error "Error: could not remove oldest backup: backup$MAX_BACKUP_INDEX"
  exit 1
fi
for ((i = MAX_BACKUP_INDEX - 1; i >= 0; i--)); do
  if [[ -e "$BACKUP_ROOT/backup$i" || -L "$BACKUP_ROOT/backup$i" ]]; then
    if ! mv -- "$BACKUP_ROOT/backup$i" "$BACKUP_ROOT/backup$((i + 1))"; then
      error "Error: could not rotate backup$i to backup$((i + 1))"
      exit 1
    fi
  fi
done

# Create a new backup0 directory, using hard links to backup1 if it exists
if [[ -d "$BACKUP_ROOT/backup1" ]]; then
  if ! cp -al -- "$BACKUP_ROOT/backup1/." "$BACKUP_ROOT/backup0/"; then
    error "Error: could not hard-link backup1 to backup0"
    exit 1
  fi
else
  if ! mkdir -- "$BACKUP_ROOT/backup0"; then
    error "Error: could not create backup0"
    exit 1
  fi
fi

# Log the start of the backup operation
logger -i -t "$LOG_TAG" -p info "Backing up from $REMOTE_SOURCE to $BACKUP_ROOT/backup0/"

# Perform the backup using rsync, capturing output and exit status
BACKUP_LOG="$BACKUP_ROOT/backup0/backup.log"
RSYNC_OUTPUT=$(mktemp "$BACKUP_ROOT/.rsync-output.XXXXXX") || {
  error "Error: could not create temporary rsync output file"
  exit 1
}
BACKUP_START=$(date +%FT%T)

if rsync -av --delete --numeric-ids -e "ssh ${SSH_OPTS[*]}" \
  "$REMOTE_SOURCE" "$BACKUP_ROOT/backup0/" > "$RSYNC_OUTPUT" 2>&1; then
  RSYNC_STATUS=0
else
  RSYNC_STATUS=$?
fi

# rsync exit 24 = some source files vanished mid-transfer; treat as success
if ((RSYNC_STATUS == 24)); then
  logger -i -t "$LOG_TAG" -p warning "Some source files vanished during transfer (rsync exit 24); treating as success."
  RSYNC_STATUS=0
fi

# Write the backup log with the start time, rsync output, and finish time.
# Remove the old log first: cp -al hard-linked it to backup1's log, and
# writing in place would overwrite the log in every backup.
rm -f -- "$BACKUP_LOG"
{
  printf 'Started: %s\n' "$BACKUP_START"
  cat -- "$RSYNC_OUTPUT"
  printf 'Finished: %s\n' "$(date +%FT%T)"
} > "$BACKUP_LOG"

# Give this backup its own directory timestamp (cp -a inherits the old one)
touch -- "$BACKUP_ROOT/backup0"

# Exit with rsync's status; the EXIT trap logs success or failure
exit "$RSYNC_STATUS"
