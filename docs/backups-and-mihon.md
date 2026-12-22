# Backups & Mihon Compatibility

## Supported Formats

| Format | Direction | Contents |
|--------|-----------|----------|
| **`.shioribk`** | Export & Import | Gzipped Protobuf archive of manga, chapters, progress, bookmarks, categories, history, tracker bindings (no tokens), extension repos, and non-secret settings |
| **Portable JSON** | Export & Import | Human-readable JSON export (`PortableLibraryExportV1`) |
| **`.tachibk`** | Import Only | Mihon/Tachiyomi gzipped Protobuf backup (gracefully skips unknown future fields) |

## Tracker `syncId` Mapping (`.tachibk`)

| Service | Mihon `syncId` | Shiori `TrackerServiceID` |
|---------|----------------|---------------------------|
| MyAnimeList | `1` | `myanimelist` |
| AniList | `2` | `anilist` |
| Kitsu | `3` | `kitsu` |
| MangaUpdates | `7` | `mangaupdates` |

Unsupported `syncId` entries produce a non-fatal warning in the restore summary.

## Safety & Secrets

- Restoring in **Replace** mode automatically saves a `pre-restore.shioribk` safety snapshot beforehand.
- OAuth/session tokens and passwords are **never** included in any backup format. Reconnect trackers in **More → Tracking** after restoring on a new device.
- Unmapped Android sources from `.tachibk` imports are created as disabled placeholders (`mihon.<id>`) so library entries and reading history remain intact.
