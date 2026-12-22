import CoreGraphics
import Foundation
import ShioriCore

/// Errors thrown when loading or validating reader page image bytes.
public enum PagePipelineError: Error, Sendable, Equatable, LocalizedError {
    case invalidImageData(pageIndex: Int)
    case decodeFailed(pageIndex: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidImageData(let pageIndex):
            String(localized: "Page \(pageIndex + 1) returned invalid or corrupt image data.")
        case .decodeFailed(let pageIndex):
            String(localized: "Page \(pageIndex + 1) could not be decoded.")
        }
    }
}

/// Two-tier image cache (`NSCache` + `DiskLRUCache`), off-main decoder, and sliding-window preloader.
public actor PageImagePipeline {
    private let memoryCache: NSCache<NSString, DecodedPageBox>
    private let diskCache: DiskLRUCache
    private var activeKeys: Set<PageCacheKey> = []
    private var aspectRatios: [PageCacheKey: Double] = [:]
    private var preloadTasks: [PageCacheKey: Task<Void, Never>] = [:]
    private var cachedOrder: [PageCacheKey] = []

    public init(
        memoryLimitBytes: Int? = nil,
        diskCache: DiskLRUCache = DiskLRUCache()
    ) {
        let cache = NSCache<NSString, DecodedPageBox>()
        if let memoryLimitBytes {
            cache.totalCostLimit = memoryLimitBytes
        } else {
            #if os(iOS)
            let available = Int(os_proc_available_memory())
            let dynamicBudget = available > 0 ? available / 4 : 140 * 1024 * 1024
            cache.totalCostLimit = min(140 * 1024 * 1024, max(32 * 1024 * 1024, dynamicBudget))
            #else
            cache.totalCostLimit = 140 * 1024 * 1024
            #endif
        }
        self.memoryCache = cache
        self.diskCache = diskCache
    }

    public func isInMemory(key: PageCacheKey) -> Bool {
        memoryCache.object(forKey: NSString(string: key.storageFilename)) != nil
    }

    public func aspectRatio(for key: PageCacheKey) -> Double? {
        aspectRatios[key]
    }

    public func loadImage(
        chapterID: Int64,
        page: Page,
        source: any PageSource,
        maxPixelSize: Int = ImageDecoder.defaultMaxPixelSize
    ) async throws -> CGImage {
        let key = PageCacheKey(chapterID: chapterID, pageIndex: page.index, contentID: page.imageURL ?? "")
        let nsKey = NSString(string: key.storageFilename)

        if let hit = memoryCache.object(forKey: nsKey) {
            return hit.image
        }

        let rawData: Data
        if let diskData = await diskCache.read(key: key), ImageMagicValidator.isValidImage(data: diskData) {
            rawData = diskData
        } else {
            let fetched = try await source.loadImageData(for: page)
            guard ImageMagicValidator.isValidImage(data: fetched) else {
                throw PagePipelineError.invalidImageData(pageIndex: page.index)
            }
            rawData = fetched
            await diskCache.write(fetched, for: key)
        }

        if let size = ImageDecoder.readPixelSize(from: rawData), size.height > 0 {
            aspectRatios[key] = Double(size.width) / Double(size.height)
        }

        guard let cgImage = ImageDecoder.decodeThumbnail(from: rawData, maxPixelSize: maxPixelSize) else {
            throw PagePipelineError.decodeFailed(pageIndex: page.index)
        }

        let box = DecodedPageBox(image: cgImage)
        memoryCache.setObject(box, forKey: nsKey, cost: box.byteCost)
        activeKeys.insert(key)
        aspectRatios[key] = box.aspectRatio
        if !cachedOrder.contains(key) {
            cachedOrder.append(key)
        }
        return cgImage
    }

    /// Prefetches `[currentIndex - 1 ... currentIndex + 4]` (relative to reading direction) and cancels stale tasks.
    public func updatePreloadWindow(
        around currentIndex: Int,
        pages: [Page],
        chapterID: Int64,
        source: any PageSource,
        maxPixelSize: Int = ImageDecoder.defaultMaxPixelSize
    ) {
        guard !pages.isEmpty else { return }
        let lower = max(0, currentIndex - 1)
        let upper = min(pages.count - 1, currentIndex + 4)

        var desiredKeys: Set<PageCacheKey> = []
        var desiredPages: [(PageCacheKey, Page)] = []
        for idx in lower...upper {
            let page = pages[idx]
            let key = PageCacheKey(chapterID: chapterID, pageIndex: page.index, contentID: page.imageURL ?? "")
            desiredKeys.insert(key)
            desiredPages.append((key, page))
        }

        for (key, task) in preloadTasks where !desiredKeys.contains(key) {
            task.cancel()
            preloadTasks.removeValue(forKey: key)
        }

        for (key, page) in desiredPages {
            if isInMemory(key: key) || preloadTasks[key] != nil { continue }
            let task = Task(priority: page.index == currentIndex ? .userInitiated : .utility) { [weak self] in
                guard let self else { return }
                _ = try? await self.loadImage(
                    chapterID: chapterID,
                    page: page,
                    source: source,
                    maxPixelSize: maxPixelSize
                )
                await self.markTaskFinished(key: key)
            }
            preloadTasks[key] = task
        }
    }

    /// Evicts all decoded memory bitmaps outside `[currentIndex - 1 ... currentIndex + 1]` on memory warning.
    public func handleMemoryWarning(keepingAround currentIndex: Int, chapterID: Int64) {
        let keepRange = (currentIndex - 1)...(currentIndex + 1)
        let keysToDrop = activeKeys.filter { key in
            key.chapterID != chapterID || !keepRange.contains(key.pageIndex)
        }
        for key in keysToDrop {
            memoryCache.removeObject(forKey: NSString(string: key.storageFilename))
            activeKeys.remove(key)
            preloadTasks[key]?.cancel()
            preloadTasks.removeValue(forKey: key)
        }
    }

    public func cancelAllPreloads() {
        for task in preloadTasks.values {
            task.cancel()
        }
        preloadTasks.removeAll()
    }

    public func clearCaches() async {
        cancelAllPreloads()
        memoryCache.removeAllObjects()
        activeKeys.removeAll()
        aspectRatios.removeAll()
        cachedOrder.removeAll()
        await diskCache.clear()
    }

    public func diskCacheSizeBytes() async -> Int64 {
        await diskCache.totalSizeBytes()
    }

    private func markTaskFinished(key: PageCacheKey) {
        preloadTasks.removeValue(forKey: key)
    }
}
