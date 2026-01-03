# Wing Tools

# wing_sd_import.sh

Usage: `./wing_sd_import.sh [--dry-run] <SD_MOUNT_PATH>`

Import recordings from a WLIVE SD card and rename them according to the hex coded FAT Timestamp and eventually available Track naming from the SE_LOG.BIN file.
Naming scheme:
* YYYMMDD-HHMMSS-NAME-ID.wav


Use --dry-run to test befor copying...

Examples:
```
copy '/Volumes/AP32-1/X_LIVE/5C233EE7/00000001.WAV' -> './Import/20260103-075514-TEST123456789012345-01.wav'
copy '/Volumes/AP32-1/X_LIVE/5C233F01/00000001.WAV' -> './Import/20260103-075602-ABCDEFGHIJKLMNOPQRS-01.wav'
copy '/Volumes/AP32-1/X_LIVE/5C233F50/00000001.WAV' -> './Import/20260103-075832-01.wav'
```