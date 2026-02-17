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

Basic examples:

**Download** (remote → local, default mode):
```bash
./rsync-manager.sh /media /tmp/backup -c config/ftp_config.json --include-all
```

**Upload** (local → remote, use `--upload`):
```bash
./rsync-manager.sh /tmp/backup /media -c config/ftp_config.json --upload --include-all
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

Use any extra native `rsync` options in one of these ways:

1. Repeat `--rsync-opt`:

```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json --rsync-opt="--copy-links" --rsync-opt="--bwlimit=2m"
```

2. Pass options after `--`:

```bash
./rsync-manager.sh /src /dst -c config/ftp_config.json -- --copy-links --bwlimit=2m --checksum
```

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

## Useful rsync recipes

| Scenario | Recommended command |
|---|---|
| Validate changes without copying files (download) | `./rsync-manager.sh /src /dst -c config/ftp_config.json --dry-run -- --itemize-changes --checksum` |
| Validate changes without copying files (upload) | `./rsync-manager.sh /src /dst -c config/ftp_config.json --upload --dry-run -- --itemize-changes --checksum` |
| Limit bandwidth | `./rsync-manager.sh /src /dst -c config/ftp_config.json -- --bwlimit=2m` |
| Follow symlinks and copy referenced content | `./rsync-manager.sh /src /dst -c config/ftp_config.json -- --copy-links` |
| Remove empty dirs in destination when filtering | `./rsync-manager.sh /src /dst -c config/ftp_config.json --include-all --delete -- --prune-empty-dirs` |
| Store partial files in dedicated directory | `./rsync-manager.sh /src /dst -c config/ftp_config.json -- --partial-dir=.rsync-partial` |
| Exclude temp and heavy directories | `./rsync-manager.sh /src /dst -c config/ftp_config.json -- --exclude='*.tmp' --exclude='node_modules/' --exclude='.git/'` |
| Upload with progress and verbose output | `./rsync-manager.sh /local/data /remote/backup -c config/ftp_config.json --upload --include-all -v` |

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
