#!/usr/bin/env sh

if [ -z "${BASH_VERSION:-}" ]; then
    exec bash "$0" "$@"
fi

set -euo pipefail

SCRIPT_NAME=$(basename "$0")
VERSION="3.1.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="${SCRIPT_DIR}"
LOG_DIR="${BASE_DIR}/logs"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOCK_FILE="/tmp/${SCRIPT_NAME}.lock"

IMAGE_EXTENSIONS="*.jpg *.jpeg *.png *.gif *.bmp *.tiff *.tif *.webp *.avif *.heic *.heif *.ico *.raw *.cr2 *.nef *.arw *.dng *.orf *.rw2"
VECTOR_EXTENSIONS="*.svg *.eps *.ai *.cdr *.dxf"
DOCUMENT_EXTENSIONS="*.pdf *.doc *.docx *.xls *.xlsx *.ppt *.pptx *.txt *.rtf *.odt *.ods *.odp *.md"
VIDEO_EXTENSIONS="*.mp4 *.avi *.mov *.wmv *.flv *.mkv *.webm *.m4v *.mpg *.mpeg *.3gp *.ogv *.ts *.mts"
AUDIO_EXTENSIONS="*.mp3 *.wav *.flac *.aac *.ogg *.m4a *.wma *.opus"
ARCHIVE_EXTENSIONS="*.zip *.rar *.7z *.tar *.gz *.bz2 *.xz *.tgz *.tbz2"
OTHER_EXTENSIONS="*.json *.xml *.csv *.psd *.xcf"

usage() {
    cat << EOF
rsync-manager.sh v${VERSION}

Description:
    Bidirectional sync tool using rsync (SSH/SFTP or rsync daemon).
    Download files from remote to local, or upload files from local to remote.
    Supports syncing directories or individual files.

Usage:
    $0 [OPTIONS] <source_path> <destination_path> [-- <extra_rsync_options...>]

Positional arguments:
    <source_path>        Source file or directory to sync from
    <destination_path>   Destination file/directory path to sync to
    
    Note: Use --upload to reverse direction (local → remote)

Filtering options:
    -e, --extensions LIST    Specific extensions (e.g. ".jpg,.png,.pdf")
    --include-all            Include all predefined categories
    --include-images         Include images (raster and vector)
    --include-docs           Include documents
    --include-videos         Include videos
    --include-audio          Include audio files
    --exclude PATTERN        Exclude an additional pattern (e.g. "*.tmp")
    --exclude-images         Exclude images (raster and vector)
    --exclude-docs           Exclude documents
    --exclude-videos         Exclude videos
    --exclude-audio          Exclude audio files
    --min-size SIZE          Minimum size (e.g. 10K, 5M, 1G)
    --max-size SIZE          Maximum size (e.g. 500K, 20M, 2G)

Connection options:
    -c, --credentials FILE   JSON credentials file (required)
    --port NUM               SSH port (default: JSON value or 22)
    --timeout SECS           Timeout (default: 30)

Behavior options:
    -d, --dry-run            Simulation mode (no changes)
    -v, --verbose            More detailed rsync output
    --delete                 Remove destination files missing on source
    --upload                 Upload mode: sync from local to remote (default: download)
    --log-dir DIR            Logs directory (default: ${LOG_DIR})
    --no-color               Compatibility flag (no effect, plain output)
    --rsync-opt OPT          Extra rsync option (repeatable)
    -h, --help               Show this help

Supported credentials JSON fields:
    host              (required)
    user              (required for SSH/SFTP)
    password          (optional if ssh_key is provided)
    ssh_key           (private key path, optional)
    port              (optional)
    remote_base_path  (optional, default "/")
    rsync_module      (optional, for rsync daemon)

Examples (DOWNLOAD mode - remote → local):
    # Download images from remote /gallery to local /data/gallery
    $0 /gallery /data/gallery -c config/ftp_config.json --include-images
    
    # Download all files and delete local files not present on remote
    $0 /media /data/media -c config/ftp_config.json --include-all --delete
    
    # Download files with size filters
    $0 /files /data/files -c config/ftp_config.json --min-size 50K --max-size 20M
    
    # Download with checksum validation (slower but more accurate)
    $0 /files /data/files -c config/ftp_config.json --include-all -- --checksum

Examples (UPLOAD mode - local → remote):
    # Upload a directory of images
    $0 /data/photos /backup/photos -c config/ftp_config.json --upload --include-images
    
    # Upload a single file (note: specify the file path directly)
    $0 /data/backup.zip /backup/ -c config/ftp_config.json --upload
    
    # Upload multiple specific files with pattern
    $0 /data/reports /backup/reports -c config/ftp_config.json --upload -e ".pdf,.xlsx"
    
    # Upload videos with bandwidth limit (5 MB/s)
    $0 /data/videos /backup/videos -c config/ftp_config.json --upload --include-videos -- --bwlimit=5m
    
    # Upload documents and delete remote files not present locally
    $0 /data/docs /backup/docs -c config/ftp_config.json --upload --include-docs --delete

Advanced rsync options:
    You can pass additional native rsync options in two ways:
    
    1) Using -- followed by rsync options:
       $0 /src /dst -c config.json -- --checksum --itemize-changes --bwlimit=10m
    
    2) Using --rsync-opt (repeatable for multiple options):
       $0 /src /dst -c config.json --rsync-opt="--checksum" --rsync-opt="--bwlimit=10m"
    
    Common native rsync options:
       --checksum         Validate files by checksum (slower, more accurate)
       --bwlimit=RATE     Limit bandwidth (e.g., 5m = 5 MB/s)
       --itemize-changes  Show detailed change list
       --copy-links       Follow symlinks and copy the referenced files
       --prune-empty-dirs Remove empty directories after filtering
       --exclude=PATTERN  Exclude files matching pattern (e.g., --exclude='*.tmp')

Option naming note:
    - This script uses English option names.
EOF
    exit 0
}

log() {
    local level=$1
    local message=$2
    local now
    now=$(date '+%Y-%m-%d %H:%M:%S')

    if [ -n "${LOG_FILE:-}" ]; then
        echo "${now} [${level}] ${message}" | tee -a "${LOG_FILE}"
    else
        echo "${now} [${level}] ${message}"
    fi

    if [ "${level}" = "ERROR" ] && [ -n "${ERROR_LOG:-}" ]; then
        echo "${now} [${level}] ${message}" >> "${ERROR_LOG}"
    fi
}

error_exit() {
    log "ERROR" "$1"
    exit 1
}

cleanup() {
    rm -f "${LOCK_FILE}"
    if [ -n "${LOG_FILE:-}" ]; then
        log "INFO" "Script finished. Cleanup completed."
    fi
}

check_dependencies() {
    local deps=("rsync" "jq")
    local missing=()
    local dep

    for dep in "${deps[@]}"; do
        if ! command -v "${dep}" >/dev/null 2>&1; then
            missing+=("${dep}")
        fi
    done

    if [ ${#missing[@]} -gt 0 ]; then
        error_exit "Missing dependencies: ${missing[*]}"
    fi
}

join_remote_path() {
    local base_path="$1"
    local remote_path="$2"

    if [ -z "${base_path}" ] || [ "${base_path}" = "/" ]; then
        echo "/${remote_path#/}"
        return
    fi

    echo "${base_path%/}/${remote_path#/}"
}

build_include_pattern() {
    local -a tokens=()
    local ext

    tokens+=("--include=*/")

    if [ -n "${EXTENSIONS}" ]; then
        IFS=',' read -ra EXT_ARRAY <<< "${EXTENSIONS}"
        for ext in "${EXT_ARRAY[@]}"; do
            ext=$(echo "${ext}" | tr -d ' ')
            if [[ "${ext}" == .* ]]; then
                tokens+=("--include=*${ext}")
            else
                tokens+=("--include=*.${ext}")
            fi
        done
    else
        if [ "${INCLUDE_IMAGES}" = "true" ] && [ "${EXCLUDE_IMAGES}" != "true" ]; then
            for ext in ${IMAGE_EXTENSIONS} ${VECTOR_EXTENSIONS}; do
                tokens+=("--include=${ext}")
            done
        fi

        if [ "${INCLUDE_DOCS}" = "true" ] && [ "${EXCLUDE_DOCS}" != "true" ]; then
            for ext in ${DOCUMENT_EXTENSIONS}; do
                tokens+=("--include=${ext}")
            done
        fi

        if [ "${INCLUDE_VIDEOS}" = "true" ] && [ "${EXCLUDE_VIDEOS}" != "true" ]; then
            for ext in ${VIDEO_EXTENSIONS}; do
                tokens+=("--include=${ext}")
            done
        fi

        if [ "${INCLUDE_AUDIO}" = "true" ] && [ "${EXCLUDE_AUDIO}" != "true" ]; then
            for ext in ${AUDIO_EXTENSIONS}; do
                tokens+=("--include=${ext}")
            done
        fi

        if [ "${INCLUDE_ALL}" = "true" ]; then
            if [ "${EXCLUDE_IMAGES}" != "true" ]; then
                for ext in ${IMAGE_EXTENSIONS} ${VECTOR_EXTENSIONS}; do
                    tokens+=("--include=${ext}")
                done
            fi
            if [ "${EXCLUDE_VIDEOS}" != "true" ]; then
                for ext in ${VIDEO_EXTENSIONS}; do
                    tokens+=("--include=${ext}")
                done
            fi
            if [ "${EXCLUDE_DOCS}" != "true" ]; then
                for ext in ${DOCUMENT_EXTENSIONS}; do
                    tokens+=("--include=${ext}")
                done
            fi
            if [ "${EXCLUDE_AUDIO}" != "true" ]; then
                for ext in ${AUDIO_EXTENSIONS}; do
                    tokens+=("--include=${ext}")
                done
            fi
            for ext in ${ARCHIVE_EXTENSIONS} ${OTHER_EXTENSIONS}; do
                tokens+=("--include=${ext}")
            done
        fi
    fi

    if [ ${#tokens[@]} -gt 1 ]; then
        local token
        for token in "${tokens[@]}"; do
            echo "${token}"
        done
        echo "--exclude=*"
    fi
}

EXTENSIONS=""
CREDENTIALS_FILE=""
PORT=""
TIMEOUT="30"
DRY_RUN=""
VERBOSE=""
DELETE_MODE=""
EXCLUDE=""
MIN_SIZE=""
MAX_SIZE=""
USE_COLOR="false"
UPLOAD_MODE="false"
RSYNC_EXTRA_OPTS=()

INCLUDE_IMAGES="false"
INCLUDE_DOCS="false"
INCLUDE_VIDEOS="false"
INCLUDE_AUDIO="false"
INCLUDE_ALL="false"

EXCLUDE_VIDEOS="false"
EXCLUDE_DOCS="false"
EXCLUDE_AUDIO="false"
EXCLUDE_IMAGES="false"

TEMP=$(getopt \
    -o e:c:dvh \
    --long extensions:,credentials:,port:,timeout:,dry-run,verbose,delete,exclude:,min-size:,max-size:,log-dir:,no-color,upload,help,include-images,include-docs,include-videos,include-audio,include-all,exclude-images,exclude-videos,exclude-docs,exclude-audio,rsync-opt: \
    -n "${SCRIPT_NAME}" -- "$@")
eval set -- "${TEMP}"

while true; do
    case "$1" in
        -e|--extensions)
            EXTENSIONS="$2"
            shift 2
            ;;
        -c|--credentials)
            CREDENTIALS_FILE="$2"
            shift 2
            ;;
        --port)
            PORT="$2"
            shift 2
            ;;
        --timeout)
            TIMEOUT="$2"
            shift 2
            ;;
        -d|--dry-run)
            DRY_RUN="--dry-run"
            shift
            ;;
        -v|--verbose)
            VERBOSE="--verbose"
            shift
            ;;
        --delete)
            DELETE_MODE="--delete"
            shift
            ;;
        --upload)
            UPLOAD_MODE="true"
            shift
            ;;
        --exclude)
            EXCLUDE="$2"
            shift 2
            ;;
        --min-size)
            MIN_SIZE="$2"
            shift 2
            ;;
        --max-size)
            MAX_SIZE="$2"
            shift 2
            ;;
        --log-dir)
            LOG_DIR="$2"
            shift 2
            ;;
        --no-color)
            USE_COLOR="false"
            shift
            ;;
        --rsync-opt)
            RSYNC_EXTRA_OPTS+=("$2")
            shift 2
            ;;
        --include-images)
            INCLUDE_IMAGES="true"
            shift
            ;;
        --include-docs)
            INCLUDE_DOCS="true"
            shift
            ;;
        --include-videos)
            INCLUDE_VIDEOS="true"
            shift
            ;;
        --include-audio)
            INCLUDE_AUDIO="true"
            shift
            ;;
        --include-all)
            INCLUDE_ALL="true"
            shift
            ;;
        --exclude-images)
            EXCLUDE_IMAGES="true"
            shift
            ;;
        --exclude-videos)
            EXCLUDE_VIDEOS="true"
            shift
            ;;
        --exclude-docs)
            EXCLUDE_DOCS="true"
            shift
            ;;
        --exclude-audio)
            EXCLUDE_AUDIO="true"
            shift
            ;;
        -h|--help)
            usage
            ;;
        --)
            shift
            break
            ;;
        *)
            error_exit "Unknown option: $1"
            ;;
    esac
done

if [ $# -lt 2 ]; then
    error_exit "At least two arguments are required: <source_path> <destination_path>"
fi

SOURCE_PATH="$1"
DEST_PATH="$2"
shift 2

if [ $# -gt 0 ]; then
    RSYNC_EXTRA_OPTS+=("$@")
fi

SIZE_REGEX='^[0-9]+([KkMmGgTtPp])?$'
if [ -n "${MIN_SIZE}" ] && ! [[ "${MIN_SIZE}" =~ ${SIZE_REGEX} ]]; then
    error_exit "Invalid value for --min-size: '${MIN_SIZE}'. Examples: 500, 50K, 20M, 1G"
fi
if [ -n "${MAX_SIZE}" ] && ! [[ "${MAX_SIZE}" =~ ${SIZE_REGEX} ]]; then
    error_exit "Invalid value for --max-size: '${MAX_SIZE}'. Examples: 500, 50K, 20M, 1G"
fi

[ -z "${CREDENTIALS_FILE}" ] && error_exit "Credentials file is required (-c, --credentials)"
[ ! -f "${CREDENTIALS_FILE}" ] && error_exit "Credentials file not found: ${CREDENTIALS_FILE}"

if [ "${UPLOAD_MODE}" = "true" ]; then
    REMOTE_PATH="${DEST_PATH}"
    LOCAL_PATH="${SOURCE_PATH}"
    # In upload mode, source must exist
    [ ! -e "${LOCAL_PATH}" ] && error_exit "Source path does not exist: ${LOCAL_PATH}"
else
    REMOTE_PATH="${SOURCE_PATH}"
    LOCAL_PATH="${DEST_PATH}"
    # Create local destination directory only in download mode
    mkdir -p "${LOCAL_PATH}"
fi

mkdir -p "${LOG_DIR}"

LOG_FILE="${LOG_DIR}/sync_${TIMESTAMP}.log"
ERROR_LOG="${LOG_DIR}/sync_${TIMESTAMP}.error.log"

if [ -f "${LOCK_FILE}" ]; then
    pid=$(cat "${LOCK_FILE}")
    if kill -0 "${pid}" >/dev/null 2>&1; then
        error_exit "Another script instance is already running (PID: ${pid})"
    else
        rm -f "${LOCK_FILE}"
    fi
fi
echo $$ > "${LOCK_FILE}"
trap cleanup EXIT INT TERM

check_dependencies

log "INFO" "Loading credentials from: ${CREDENTIALS_FILE}"
if ! jq empty "${CREDENTIALS_FILE}" >/dev/null 2>&1; then
    error_exit "Invalid JSON file: ${CREDENTIALS_FILE}"
fi

FTP_HOST=$(jq -r '.host' "${CREDENTIALS_FILE}")
FTP_PORT=$(jq -r '.port // "22"' "${CREDENTIALS_FILE}")
FTP_USER=$(jq -r '.user // empty' "${CREDENTIALS_FILE}")
FTP_PASS=$(jq -r '.password // empty' "${CREDENTIALS_FILE}")
SSH_KEY=$(jq -r '.ssh_key // empty' "${CREDENTIALS_FILE}")
RSYNC_MODULE=$(jq -r '.rsync_module // empty' "${CREDENTIALS_FILE}")
FTP_BASE_PATH=$(jq -r '.remote_base_path // "/"' "${CREDENTIALS_FILE}")

[ -n "${PORT}" ] && FTP_PORT="${PORT}"
[ -z "${FTP_HOST}" ] && error_exit "Host not found in credentials"

if [ -n "${RSYNC_MODULE}" ]; then
    log "INFO" "Connection mode: rsync daemon"
else
    [ -z "${FTP_USER}" ] && error_exit "User not found in credentials"
    if [ -z "${FTP_PASS}" ] && [ -z "${SSH_KEY}" ]; then
        error_exit "'password' or 'ssh_key' is required for SSH/SFTP connection"
    fi
fi

if [ -n "${SSH_KEY}" ] && [ ! -f "${SSH_KEY}" ]; then
    error_exit "ssh_key file does not exist: ${SSH_KEY}"
fi

REMOTE_EFFECTIVE_PATH=$(join_remote_path "${FTP_BASE_PATH}" "${REMOTE_PATH}")

RSYNC_OPTS=(
    "-a"
    "--compress"
    "--progress"
    "--human-readable"
    "--timeout=${TIMEOUT}"
    "--partial"
    "--stats"
)

[ -n "${VERBOSE}" ] && RSYNC_OPTS+=("--verbose")
[ -n "${DRY_RUN}" ] && RSYNC_OPTS+=("--dry-run")
[ -n "${DELETE_MODE}" ] && RSYNC_OPTS+=("--delete")
[ -n "${MIN_SIZE}" ] && RSYNC_OPTS+=("--min-size=${MIN_SIZE}")
[ -n "${MAX_SIZE}" ] && RSYNC_OPTS+=("--max-size=${MAX_SIZE}")
[ -n "${EXCLUDE}" ] && RSYNC_OPTS+=("--exclude=${EXCLUDE}")

mapfile -t FILTER_TOKENS < <(build_include_pattern)
if [ ${#FILTER_TOKENS[@]} -gt 0 ]; then
    token=""
    for token in "${FILTER_TOKENS[@]}"; do
        RSYNC_OPTS+=("${token}")
    done
fi

if [ ${#RSYNC_EXTRA_OPTS[@]} -gt 0 ]; then
    RSYNC_OPTS+=("${RSYNC_EXTRA_OPTS[@]}")
fi

USE_SSHPASS="false"
if [ -n "${RSYNC_MODULE}" ]; then
    if [ -n "${FTP_USER}" ]; then
        REMOTE_FULL_PATH="${FTP_USER}@${FTP_HOST}::${RSYNC_MODULE%/}/${REMOTE_EFFECTIVE_PATH#/}/"
    else
        REMOTE_FULL_PATH="${FTP_HOST}::${RSYNC_MODULE%/}/${REMOTE_EFFECTIVE_PATH#/}/"
    fi
else
    SSH_PARTS=(
        "ssh"
        "-p" "${FTP_PORT}"
        "-o" "StrictHostKeyChecking=no"
        "-o" "ConnectTimeout=${TIMEOUT}"
        "-o" "ConnectionAttempts=3"
    )

    if [ -n "${SSH_KEY}" ]; then
        SSH_PARTS+=("-i" "${SSH_KEY}")
    fi

    if [ -n "${FTP_PASS}" ]; then
        if command -v sshpass >/dev/null 2>&1; then
            USE_SSHPASS="true"
        else
            error_exit "Password was provided but sshpass is not installed"
        fi
    fi

    printf -v SSH_CMD '%q ' "${SSH_PARTS[@]}"
    SSH_CMD=${SSH_CMD% }
    RSYNC_OPTS+=("-e" "${SSH_CMD}")
    REMOTE_FULL_PATH="${FTP_USER}@${FTP_HOST}:${REMOTE_EFFECTIVE_PATH#/}/"
fi

# Handle local path: add trailing slash only for directories
if [ -d "${LOCAL_PATH}" ]; then
    LOCAL_FULL_PATH="${LOCAL_PATH%/}/"
else
    # It's a file, don't add trailing slash
    LOCAL_FULL_PATH="${LOCAL_PATH}"
fi

if [ "${UPLOAD_MODE}" = "true" ]; then
    SOURCE_FULL_PATH="${LOCAL_FULL_PATH}"
    DEST_FULL_PATH="${REMOTE_FULL_PATH}"
    SYNC_MODE="UPLOAD"
else
    SOURCE_FULL_PATH="${REMOTE_FULL_PATH}"
    DEST_FULL_PATH="${LOCAL_FULL_PATH}"
    SYNC_MODE="DOWNLOAD"
fi

log "INFO" "Starting synchronization v${VERSION} [${SYNC_MODE} mode]"
log "INFO" "Source: ${SOURCE_FULL_PATH}"
log "INFO" "Destination: ${DEST_FULL_PATH}"

if [ "${USE_SSHPASS}" = "true" ]; then
    export SSHPASS="${FTP_PASS}"
    if ! sshpass -e rsync "${RSYNC_OPTS[@]}" "${SOURCE_FULL_PATH}" "${DEST_FULL_PATH}" >> "${LOG_FILE}" 2>> "${ERROR_LOG}"; then
        error_exit "Rsync failed. Check ${ERROR_LOG}"
    fi
else
    if ! rsync "${RSYNC_OPTS[@]}" "${SOURCE_FULL_PATH}" "${DEST_FULL_PATH}" >> "${LOG_FILE}" 2>> "${ERROR_LOG}"; then
        error_exit "Rsync failed. Check ${ERROR_LOG}"
    fi
fi

log "INFO" "Synchronization completed"
log "INFO" "Log: ${LOG_FILE}"

if [ -s "${ERROR_LOG}" ]; then
    log "WARN" "Warnings/errors found in: ${ERROR_LOG}"
else
    log "INFO" "No errors detected"
fi

exit 0