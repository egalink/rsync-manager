# rsync-manager.sh

Linux script for bidirectional file synchronization with `rsync`.

- Script name: `rsync-manager.sh`
- Version: `3.1.0`
- Modes: **Download** (remote → local) or **Upload** (local → remote)
- Supported execution modes:
    - `./rsync-manager.sh`
    - `sh rsync-manager.sh`
    - `bash rsync-manager.sh`

## Features

- **Bidirectional sync**: Download from remote to local, or upload from local to remote.
- Efficient incremental synchronization with `rsync`.
- SSH/SFTP support (password or SSH key) and `rsync daemon` support.
- Filters by category, extension, and size.
- Extra `rsync` options passthrough for advanced use cases.
- Per-run logs under `logs/`.

## Requirements

Required dependencies:

- `rsync`
- `jq`

Optional dependency:

- `sshpass` (only if you use password auth over SSH/SFTP)

Install on Debian/Ubuntu:

```bash
sudo apt-get update
sudo apt-get install -y rsync jq
sudo apt-get install -y sshpass
```

## Project structure

```text
rsync-manager.sh/
├── rsync-manager.sh
└── LICENSE
└── README.md
└── logs/
```

## Quick start

```bash
chmod +x rsync-manager.sh
./rsync-manager.sh [OPTIONS] <source_directory> <destination_directory>
```

Also valid:

```bash
sh rsync-manager.sh [OPTIONS] <source_directory> <destination_directory>
bash rsync-manager.sh [OPTIONS] <source_directory> <destination_directory>
```

### Understanding source and destination paths

The script handles **files and directories** differently:

**For directories** (most common):
- Source: `/data/photos` → syncs the **contents** of the directory
- Destination: `/backup/photos` → creates this directory if it doesn't exist (download mode only)

**For individual files** (upload mode):
- Source: `/data/backup.tar.gz` → syncs this **specific file**
- Destination: `/backup/` → the directory where the file will be placed

Basic examples:

**Download** (remote → local, default mode):
```bash
./rsync-manager.sh /media /tmp/backup -c config/ftp_config.json --include-all
```

**Upload directory** (local → remote, use `--upload`):
```bash
./rsync-manager.sh /tmp/backup /media -c config/ftp_config.json --upload --include-all
```

**Upload single file** (local → remote):
```bash
./rsync-manager.sh /tmp/backup.zip /media/ -c config/ftp_config.json --upload
```

## Script options

### Connection

- `-c, --credentials FILE` (required)
- `--port NUM`
- `--timeout SECONDS`

### Filtering

- `-e, --extensions LIST`
- `--include-images`
- `--exclude-images`
- `--include-docs`
- `--include-videos`
- `--include-audio`
- `--include-all`
- `--exclude-videos`
- `--exclude-docs`
- `--exclude-audio`
- `--exclude PATTERN`
- `--min-size SIZE`
- `--max-size SIZE`

Valid size formats:

- `500`
- `50K`
- `20M`
- `1G`
- `2T`

### Behavior

- `-d, --dry-run`
- `-v, --verbose`
- `--delete` (removes destination files missing on source)
- `--upload` (enables upload mode: local → remote)
- `--log-dir DIR`
- `--rsync-opt OPT` (repeatable)
- `-h, --help`

## Native rsync features (passthrough)

The script allows you to use **any native rsync option** beyond what's built into the script. There are two equivalent ways to do this:

### Method 1: Using `--` separator (Recommended)

Pass rsync options after `--` at the end of the command:

```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json --include-all -- --copy-links --bwlimit=2m --checksum
```

Everything after `--` is passed directly to rsync.

### Method 2: Using `--rsync-opt` (Repeatable)

Use `--rsync-opt` multiple times for each option:

```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json --rsync-opt="--copy-links" --rsync-opt="--bwlimit=2m"
```

### Practical examples with advanced rsync options

**Validate before syncing (with checksum):**
```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json --dry-run -- --checksum --itemize-changes
```

**Upload with bandwidth limit (10 MB/s):**
```bash
./rsync-manager.sh /local/videos /remote/videos -c config/ftp_config.json --upload -- --bwlimit=10m
```

**Follow symlinks and copy the actual files:**
```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json -- --copy-links
```

**Show detailed changes during sync:**
```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json -v -- --itemize-changes
```

**Exclude specific patterns:**
```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json -- --exclude='*.tmp' --exclude='node_modules/'
```

**Preserve hard links:**
```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json -- --hard-links
```

**Skip files based on modification time:**
```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json -- --update
```

### Common native rsync options

| Option | Description |
|--------|-------------|
| `--checksum` | Verify files by checksum instead of time/size (slower, more accurate) |
| `--bwlimit=RATE` | Limit bandwidth (e.g., `5m` = 5 MB/s, `500k` = 500 KB/s) |
| `--itemize-changes` | Show detailed list of changes |
| `--copy-links` | Follow symlinks and copy the referenced files |
| `--prune-empty-dirs` | Remove empty directories after filtering |
| `--exclude=PATTERN` | Exclude files matching pattern |
| `--hard-links` | Preserve hard links |
| `--update` | Skip files that are newer on the destination |
| `--inplace` | Update files in-place (no temp file) |
| `--append` | Append data to shorter files |

## Option naming vs rsync option collisions

Some script options intentionally mirror native `rsync` options (for example `--delete`, `--exclude`, `--min-size`, `--max-size`) to keep CLI usage intuitive.

If you want to avoid ambiguity, here are practical alternatives:

- **Keep current names (recommended):** easiest for users; consistent with `rsync` behavior.
- **Namespace script-only options:** e.g. `--sync-credentials`, `--sync-include-images`, `--sync-log-dir`.
- **Strict passthrough mode:** reserve all native names for `rsync`, and require script options to use a prefix.

How to validate whether to rename or keep:

- Run both forms in `--dry-run` and compare generated behavior.
- Check whether your team confuses script options with passthrough options.
- If confusion appears, migrate to prefixed aliases while keeping backward compatibility.

Current policy in this repo:

- English option names are used (`--credentials`).

## Credentials JSON format

### 1) SSH/SFTP with key (recommended)

```json
{
    "host": "example.com",
    "port": 22,
    "user": "backup",
    "ssh_key": "/home/user/.ssh/id_ed25519",
    "remote_base_path": "/"
}
```

### 2) SSH/SFTP with password

```json
{
    "host": "example.com",
    "port": 22,
    "user": "backup",
    "password": "YOUR_PASSWORD",
    "remote_base_path": "/"
}
```

### 3) rsync daemon

```json
{
    "host": "rsync.example.com",
    "user": "backup",
    "rsync_module": "public",
    "remote_base_path": "/"
}
```

## Examples

### Important: Files vs Directories

The script automatically detects whether you're syncing **files** or **directories**:

- **Directories**: When the source is a directory, rsync syncs its **contents**
- **Individual files**: When the source is a file, rsync syncs that **specific file**

Examples:
```bash
# This syncs the CONTENTS of /data/photos/ to /backup/photos/
./rsync-manager.sh /data/photos /backup/photos -c config.json --upload

# This syncs the FILE /data/backup.zip to /backup/backup.zip
./rsync-manager.sh /data/backup.zip /backup/ -c config.json --upload
```

### Download mode (remote → local)

Images only:

```bash
./rsync-manager.sh /gallery /data/gallery -c config/ftp_config.json --include-images
```

Everything except images:

```bash
./rsync-manager.sh /media /data/media -c config/ftp_config.json --include-all --exclude-images
```

Images + documents and remove stale local files:

```bash
./rsync-manager.sh /media /data/media -c config/ftp_config.json --include-images --include-docs --delete
```

Custom extensions:

```bash
./rsync-manager.sh /repos /data/repos -c config/ftp_config.json -e ".zip,.tar,.gz"
```

Size filtering:

```bash
./rsync-manager.sh /files /data/files -c config/ftp_config.json --include-all --min-size 50K --max-size 20M
```

Dry-run + extra rsync options:

```bash
./rsync-manager.sh /files /data/files -c config/ftp_config.json --include-all --dry-run -- --checksum --itemize-changes
```

### Upload mode (local → remote)

#### Upload directories

Upload images from local to remote:

```bash
./rsync-manager.sh /data/photos /backup/photos -c config/ftp_config.json --upload --include-images
```

Upload videos with bandwidth limit:

```bash
./rsync-manager.sh /data/videos /backup/videos -c config/ftp_config.json --upload --include-videos -- --bwlimit=5m
```

Upload documents and delete remote files not present locally:

```bash
./rsync-manager.sh /data/docs /backup/docs -c config/ftp_config.json --upload --include-docs --delete
```

Upload all files with dry-run:

```bash
./rsync-manager.sh /data/backup /remote/backup -c config/ftp_config.json --upload --include-all --dry-run
```

#### Upload individual files

Upload a single file (specify file path as source):

```bash
./rsync-manager.sh /data/database-backup.sql /backup/ -c config/ftp_config.json --upload
```

Upload a compressed archive:

```bash
./rsync-manager.sh /tmp/project.tar.gz /backup/archives/ -c config/ftp_config.json --upload
```

Upload a large file with progress and bandwidth limit:

```bash
./rsync-manager.sh /data/video.mp4 /backup/videos/ -c config/ftp_config.json --upload -v -- --bwlimit=10m
```

#### Upload with specific extensions

Upload only PDF and Excel files from a directory:

```bash
./rsync-manager.sh /data/reports /backup/reports -c config/ftp_config.json --upload -e ".pdf,.xlsx"
```

## Useful rsync recipes

| Scenario | Recommended command |
|---|---|
| **Download recipes** | |
| Validate changes without copying files | `./rsync-manager.sh /src /dst -c config/ftp_config.json --dry-run -- --itemize-changes --checksum` |
| Download with bandwidth limit (2 MB/s) | `./rsync-manager.sh /src /dst -c config/ftp_config.json -- --bwlimit=2m` |
| Download and follow symlinks | `./rsync-manager.sh /src /dst -c config/ftp_config.json -- --copy-links` |
| Download and remove empty dirs | `./rsync-manager.sh /src /dst -c config/ftp_config.json --include-all --delete -- --prune-empty-dirs` |
| Download excluding patterns | `./rsync-manager.sh /src /dst -c config/ftp_config.json -- --exclude='*.tmp' --exclude='node_modules/' --exclude='.git/'` |
| **Upload recipes** | |
| Upload and validate without copying | `./rsync-manager.sh /src /dst -c config/ftp_config.json --upload --dry-run -- --itemize-changes --checksum` |
| Upload single file with progress | `./rsync-manager.sh /data/backup.tar.gz /backup/ -c config/ftp_config.json --upload -v` |
| Upload directory with bandwidth limit | `./rsync-manager.sh /local/data /remote/backup -c config/ftp_config.json --upload --include-all -- --bwlimit=5m` |
| Upload and skip newer remote files | `./rsync-manager.sh /local/docs /remote/docs -c config/ftp_config.json --upload -- --update` |
| Upload large file in-place (no temp) | `./rsync-manager.sh /data/bigfile.iso /backup/ -c config/ftp_config.json --upload -- --inplace` |
| **Both modes** | |
| Sync with checksum validation | `./rsync-manager.sh /src /dst -c config/ftp_config.json --include-all -- --checksum` |
| Show detailed change list | `./rsync-manager.sh /src /dst -c config/ftp_config.json -v -- --itemize-changes` |
| Preserve hard links | `./rsync-manager.sh /src /dst -c config/ftp_config.json -- --hard-links` |

## Troubleshooting

If password auth fails:

```bash
sudo apt-get install -y sshpass
```

If SSH key auth fails because of permissions:

```bash
chmod 600 /path/to/private_key
```

## License

This project uses the MIT license. See `LICENSE`.
