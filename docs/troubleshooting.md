# Troubleshooting

## Source Shows Challenge / Cloudflare Error
Open the manga detail page or source catalog and tap the **WebView** (`safari`) button or **Verify in WebView** prompt. Complete verification manually and tap **Done** to sync cookies back into that source's isolated cookie jar.

## Downloads Paused Automatically
- **Cellular Restricted:** Connect to Wi-Fi or disable **Download on Wi-Fi Only** in **More → Downloads → Download Settings**.
- **Insufficient Storage:** Free device space or remove read chapters in **More → Download Storage**.
- **HTTP 429 / Rate Limited:** The source requested a cooldown; wait briefly or retry failed items from the queue.

## Database & Cache Diagnostics
1. Open **More → Diagnostics**.
2. Tap **Run Integrity Check** to execute SQLite `PRAGMA quick_check`.
3. Tap **Optimize & Prune Stale Previews** to refresh planner indexes and remove unreferenced preview entries.
4. Tap **Clear Image Caches** to reclaim cover and reader disk cache space without deleting downloads or reading progress.
5. Keep **Redact manga titles & history** enabled and tap **Export Diagnostics Bundle** to save a sanitized JSON report when filing a bug.
