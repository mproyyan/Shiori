import Foundation
import JavaScriptCore
import ShioriCore

/// Isolated JavaScript execution instance bound to a single dedicated `JSWorkerThread`.
final class ExtensionWorker: @unchecked Sendable {
    let manifest: ExtensionManifestDTO
    let config: RuntimeConfiguration
    let logBuffer: ExtensionLogBuffer

    private let workerThread: JSWorkerThread
    private let serialGate = AsyncSerialGate()
    private let httpBridge: HTTPBridge
    private let htmlBridge: HTMLBridge
    private let storageBridge: StorageBridge

    // Owned and accessed ONLY on `workerThread`.
    private var virtualMachine: JSVirtualMachine?
    private var context: JSContext?

    private let stateLock = NSLock()
    private var currentState: ExtensionLifecycleState = .unloaded
    private var lastUsedDate: Date = Date()
    private var nextInvokeID = 1
    private var pendingInvocations: [Int: OnceContinuation<Data>] = [:]
    private var activeTimers: [Int: Task<Void, Never>] = [:]
    private var activeHTTPTasks: [Task<Void, Never>] = []

    init(
        manifest: ExtensionManifestDTO,
        config: RuntimeConfiguration,
        logBuffer: ExtensionLogBuffer,
        allowInsecureHTTPByUser: Bool
    ) {
        self.manifest = manifest
        self.config = config
        self.logBuffer = logBuffer
        self.workerThread = JSWorkerThread(name: "com.mproyyan.Shiori.js.\(manifest.id)")

        let validator = URLValidator(
            allowInsecureHTTP: manifest.allowInsecureHTTP && allowInsecureHTTPByUser,
            resolveDNS: config.resolveDNSForSSRF
        )
        self.httpBridge = HTTPBridge(
            sourceID: manifest.id,
            validator: validator,
            maxRequestsPerCall: config.maxHTTPRequestsPerCall,
            maxResponseBytes: config.maxHTTPResponseBytes,
            defaultTimeoutSeconds: config.defaultTimeoutSeconds,
            cookieStorage: config.cookieStorageProvider?(manifest.id),
            userAgentProvider: config.userAgentProvider,
            verifiedWebViewTransport: config.verifiedWebViewTransport,
            configurationFactory: config.urlSessionConfigurationFactory
        )
        self.htmlBridge = HTMLBridge(
            maxInputBytes: config.maxHTMLInputBytes,
            maxActiveDocuments: config.maxActiveDOMDocuments
        )
        self.storageBridge = StorageBridge(
            sourceID: manifest.id,
            maxStorageBytes: config.maxStorageBytes,
            storageDirectory: config.storageDirectory
        )
    }

    var state: ExtensionLifecycleState {
        stateLock.lock()
        defer { stateLock.unlock() }
        return currentState
    }

    var lastUsedAt: Date {
        stateLock.lock()
        defer { stateLock.unlock() }
        return lastUsedDate
    }

    var activeDOMDocumentCount: Int {
        htmlBridge.activeDocumentCount
    }

    var activeDOMElementCount: Int {
        htmlBridge.activeElementCount
    }

    func load(script: String) async throws {
        setState(.loading)
        workerThread.start()

        let sourceURL = URL(string: "shiori://extensions/\(manifest.id)/index.js")

        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let once = OnceContinuation(continuation)
                let enqueued = workerThread.enqueue { [weak self] in
                    guard let self else {
                        once.resume(throwing: RuntimeError.notLoaded(extensionID: "released"))
                        return
                    }
                    do {
                        try self.bootContext(script: script, sourceURL: sourceURL)
                        self.setState(.ready)
                        self.touchLastUsed()
                        once.resume(returning: ())
                    } catch {
                        self.setState(.faulted)
                        self.teardownContextOnWorkerThread()
                        once.resume(throwing: error)
                    }
                }
                if !enqueued {
                    once.resume(throwing: RuntimeError.workerFaulted(extensionID: self.manifest.id))
                }
            }
        } catch {
            setState(.faulted)
            workerThread.stop()
            httpBridge.invalidate()
            throw error
        }
    }

    func invoke(
        method: String,
        argumentsJSON: String,
        timeoutSeconds: TimeInterval? = nil
    ) async throws -> Data {
        await serialGate.acquire()
        defer { Task { await serialGate.release() } }
        return try await invokeLocked(
            method: method,
            argumentsJSON: argumentsJSON,
            timeoutSeconds: timeoutSeconds
        )
    }

    private func invokeLocked(
        method: String,
        argumentsJSON: String,
        timeoutSeconds: TimeInterval?
    ) async throws -> Data {
        let current = state
        if current == .faulted {
            throw RuntimeError.workerFaulted(extensionID: manifest.id)
        }
        guard current == .ready else {
            throw RuntimeError.notLoaded(extensionID: manifest.id)
        }

        let effectiveTimeout = max(
            0.05,
            min(timeoutSeconds ?? config.defaultTimeoutSeconds, config.maxTimeoutSeconds)
        )

        httpBridge.resetCallBudget()
        htmlBridge.disposeAll()
        touchLastUsed()

        defer {
            htmlBridge.disposeAll()
            cancelActiveTimers()
            cancelActiveHTTPTasks()
            touchLastUsed()
        }

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            let once = OnceContinuation(continuation)
            let invokeID = registerPendingInvocation(once)

            let watchdog = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(effectiveTimeout))
                } catch {
                    return
                }
                guard let self else { return }
                let timedOut = self.takePendingInvocation(id: invokeID)
                if let timedOut {
                    self.setState(.faulted)
                    self.httpBridge.cancelAllRequests()
                    self.cancelActiveTimers()
                    self.cancelActiveHTTPTasks()
                    self.htmlBridge.disposeAll()
                    // Stop accepting future work onto the potentially wedged thread.
                    self.workerThread.stop()
                    self.logBuffer.append(
                        level: .error,
                        message: "Invocation '\(method)' timed out after \(effectiveTimeout)s; worker marked faulted."
                    )
                    timedOut.resume(throwing: RuntimeError.timeout(seconds: effectiveTimeout))
                }
            }

            let enqueued = workerThread.enqueue { [weak self] in
                guard let self else {
                    watchdog.cancel()
                    once.resume(throwing: RuntimeError.notLoaded(extensionID: "released"))
                    return
                }
                guard let context = self.context else {
                    watchdog.cancel()
                    self.takePendingInvocation(id: invokeID)?.resume(
                        throwing: RuntimeError.notLoaded(extensionID: self.manifest.id)
                    )
                    return
                }
                guard let fn = context.objectForKeyedSubscript("__shioriInvoke"), !fn.isUndefined else {
                    watchdog.cancel()
                    self.takePendingInvocation(id: invokeID)?.resume(
                        throwing: RuntimeError.workerFaulted(extensionID: self.manifest.id)
                    )
                    return
                }
                fn.call(withArguments: [invokeID, method, argumentsJSON])
            }

            if !enqueued {
                watchdog.cancel()
                takePendingInvocation(id: invokeID)?.resume(
                    throwing: RuntimeError.workerFaulted(extensionID: manifest.id)
                )
            } else {
                // Keep watchdog cancelled automatically once continuation finishes via finishInvocation.
                stateLock.lock()
                invocationWatchdogs[invokeID] = watchdog
                stateLock.unlock()
            }
        }
    }

    private var invocationWatchdogs: [Int: Task<Void, Never>] = [:]

    func unload() async {
        let previousState = state
        guard previousState != .unloaded else { return }

        setState(.unloading)
        cancelActiveTimers()
        cancelActiveHTTPTasks()
        httpBridge.cancelAllRequests()
        htmlBridge.disposeAll()
        failAllPendingInvocations(with: RuntimeError.notLoaded(extensionID: manifest.id))

        if previousState != .faulted {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let enqueued = workerThread.enqueue { [weak self] in
                    self?.teardownContextOnWorkerThread()
                    continuation.resume()
                }
                if !enqueued {
                    continuation.resume()
                }
            }
        }

        workerThread.stop()
        httpBridge.invalidate()
        setState(.unloaded)
    }

    // MARK: - Worker Thread Context Boot & Teardown

    private func bootContext(script: String, sourceURL: URL?) throws {
        guard let vm = JSVirtualMachine(), let ctx = JSContext(virtualMachine: vm) else {
            throw RuntimeError.jsException(message: "Failed to initialize JavaScriptCore context.", stack: nil, line: nil)
        }

        var capturedError: RuntimeError?
        ctx.exceptionHandler = { _, exception in
            guard let exception else { return }
            capturedError = Self.parseJSException(exception)
        }

        installNativeHooks(into: ctx)

        ctx.evaluateScript(JSShimSource.source, withSourceURL: URL(string: "shiori://runtime/shim.js"))
        if let err = capturedError {
            throw err
        }

        // Support CommonJS `module.exports` in addition to `globalThis.ShioriExtension`.
        ctx.evaluateScript("var module = { exports: {} }; var exports = module.exports;")
        ctx.evaluateScript(script, withSourceURL: sourceURL)
        if let err = capturedError {
            throw err
        }

        let hasExtension = ctx.objectForKeyedSubscript("__shioriHasExtension")?.call(withArguments: [])?.toBool() ?? false
        guard hasExtension else {
            throw RuntimeError.invalidManifest(
                "Extension script must export an object via 'globalThis.ShioriExtension' or 'module.exports'."
            )
        }

        self.virtualMachine = vm
        self.context = ctx
    }

    private func teardownContextOnWorkerThread() {
        if let ctx = context {
            ctx.exceptionHandler = nil
            ctx.objectForKeyedSubscript("__shioriTeardown")?.call(withArguments: [])
        }
        context = nil
        virtualMachine = nil
    }

    // MARK: - Native Host Hooks (weak self only to prevent retain cycles)

    private func installNativeHooks(into ctx: JSContext) {
        let runtimeInfoBlock: @convention(block) () -> String = { [weak self] in
            guard let self else { return "{}" }
            let info: [String: String] = [
                "hostVersion": self.config.hostVersion,
                "apiVersion": "\(self.config.supportedAPIVersion.major).\(self.config.supportedAPIVersion.minor)",
                "platform": "ios"
            ]
            return Self.jsonString(info)
        }
        ctx.setObject(runtimeInfoBlock, forKeyedSubscript: "__shioriNativeRuntimeInfo" as NSString)

        let logBlock: @convention(block) (String, String) -> Void = { [weak self] levelString, message in
            guard let self else { return }
            let level = ExtensionLogLevel(rawValue: levelString.lowercased()) ?? .log
            self.logBuffer.append(level: level, message: message)
        }
        ctx.setObject(logBlock, forKeyedSubscript: "__shioriNativeLog" as NSString)

        let invokeDoneBlock: @convention(block) (Int, JSValue, JSValue) -> Void = { [weak self] invokeID, resultValue, errorValue in
            guard let self else { return }
            let resultJSON = resultValue.isNull || resultValue.isUndefined ? nil : resultValue.toString()
            let errorJSON = errorValue.isNull || errorValue.isUndefined ? nil : errorValue.toString()
            self.completeInvocation(id: invokeID, resultJSON: resultJSON, errorJSON: errorJSON)
        }
        ctx.setObject(invokeDoneBlock, forKeyedSubscript: "__shioriNativeInvokeDone" as NSString)

        // Timers
        let scheduleTimerBlock: @convention(block) (Int, Double) -> Void = { [weak self] timerID, delayMs in
            guard let self else { return }
            let task = Task { [weak self] in
                do {
                    try await Task.sleep(for: .milliseconds(Int64(delayMs)))
                } catch {
                    return
                }
                guard let self else { return }
                self.removeTimer(id: timerID)
                self.workerThread.enqueue { [weak self] in
                    self?.context?.objectForKeyedSubscript("__shioriFireTimer")?.call(withArguments: [timerID])
                }
            }
            self.storeTimer(id: timerID, task: task)
        }
        ctx.setObject(scheduleTimerBlock, forKeyedSubscript: "__shioriNativeScheduleTimer" as NSString)

        let cancelTimerBlock: @convention(block) (Int) -> Void = { [weak self] timerID in
            self?.cancelTimer(id: timerID)
        }
        ctx.setObject(cancelTimerBlock, forKeyedSubscript: "__shioriNativeCancelTimer" as NSString)

        // HTTP
        let httpRequestBlock: @convention(block) (Int, String) -> Void = { [weak self] requestID, optionsJSON in
            guard let self else { return }
            let task = Task { [weak self] in
                guard let self else { return }
                do {
                    guard let data = optionsJSON.data(using: .utf8) else {
                        throw RuntimeError.invalidBridgeArguments("HTTP request options are not valid UTF-8.")
                    }
                    let req = try JSONDecoder().decode(HTTPBridgeRequest.self, from: data)
                    let response = try await self.httpBridge.request(req)
                    let responseJSON = String(data: try JSONEncoder().encode(response), encoding: .utf8) ?? "{}"
                    self.workerThread.enqueue { [weak self] in
                        self?.context?.objectForKeyedSubscript("__shioriSettleHttp")?.call(
                            withArguments: [requestID, responseJSON, NSNull()]
                        )
                    }
                } catch {
                    let errJSON = Self.errorEnvelopeJSON(error)
                    self.workerThread.enqueue { [weak self] in
                        self?.context?.objectForKeyedSubscript("__shioriSettleHttp")?.call(
                            withArguments: [requestID, NSNull(), errJSON]
                        )
                    }
                }
            }
            self.storeHTTPTask(task)
        }
        ctx.setObject(httpRequestBlock, forKeyedSubscript: "__shioriNativeHttpRequest" as NSString)

        // HTML (SwiftSoup)
        let htmlParseBlock: @convention(block) (String, JSValue) -> String = { [weak self] html, baseURLValue in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            let baseURL = baseURLValue.isNull || baseURLValue.isUndefined ? nil : baseURLValue.toString()
            return Self.envelope { try self.htmlBridge.parse(html: html, baseURL: baseURL) }
        }
        ctx.setObject(htmlParseBlock, forKeyedSubscript: "__shioriNativeHtmlParse" as NSString)

        let htmlSelectBlock: @convention(block) (Int, String) -> String = { [weak self] handleID, css in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { try self.htmlBridge.select(handleID: handleID, css: css) }
        }
        ctx.setObject(htmlSelectBlock, forKeyedSubscript: "__shioriNativeHtmlSelect" as NSString)

        let htmlSelectFirstBlock: @convention(block) (Int, String) -> String = { [weak self] handleID, css in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { try self.htmlBridge.selectFirst(handleID: handleID, css: css) }
        }
        ctx.setObject(htmlSelectFirstBlock, forKeyedSubscript: "__shioriNativeHtmlSelectFirst" as NSString)

        let htmlTextBlock: @convention(block) (Int) -> String = { [weak self] handleID in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { try self.htmlBridge.text(handleID: handleID) }
        }
        ctx.setObject(htmlTextBlock, forKeyedSubscript: "__shioriNativeHtmlText" as NSString)

        let htmlOwnTextBlock: @convention(block) (Int) -> String = { [weak self] handleID in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { try self.htmlBridge.ownText(handleID: handleID) }
        }
        ctx.setObject(htmlOwnTextBlock, forKeyedSubscript: "__shioriNativeHtmlOwnText" as NSString)

        let htmlAttrBlock: @convention(block) (Int, String) -> String = { [weak self] handleID, name in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { try self.htmlBridge.attr(handleID: handleID, name: name) }
        }
        ctx.setObject(htmlAttrBlock, forKeyedSubscript: "__shioriNativeHtmlAttr" as NSString)

        let htmlAbsUrlBlock: @convention(block) (Int, String) -> String = { [weak self] handleID, name in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { try self.htmlBridge.absUrl(handleID: handleID, name: name) }
        }
        ctx.setObject(htmlAbsUrlBlock, forKeyedSubscript: "__shioriNativeHtmlAbsUrl" as NSString)

        let htmlOuterBlock: @convention(block) (Int) -> String = { [weak self] handleID in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { try self.htmlBridge.html(handleID: handleID) }
        }
        ctx.setObject(htmlOuterBlock, forKeyedSubscript: "__shioriNativeHtmlOuter" as NSString)

        let htmlInnerBlock: @convention(block) (Int) -> String = { [weak self] handleID in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { try self.htmlBridge.innerHtml(handleID: handleID) }
        }
        ctx.setObject(htmlInnerBlock, forKeyedSubscript: "__shioriNativeHtmlInner" as NSString)

        let htmlDisposeBlock: @convention(block) (Int) -> Void = { [weak self] docID in
            self?.htmlBridge.dispose(docID: docID)
        }
        ctx.setObject(htmlDisposeBlock, forKeyedSubscript: "__shioriNativeHtmlDispose" as NSString)

        // Crypto
        let sha256Block: @convention(block) (String, Bool) -> String = { input, isBase64 in
            Self.envelope { try CryptoBridge.sha256(input, isBase64: isBase64) }
        }
        ctx.setObject(sha256Block, forKeyedSubscript: "__shioriNativeCryptoSha256" as NSString)

        let md5Block: @convention(block) (String, Bool) -> String = { input, isBase64 in
            Self.envelope { try CryptoBridge.md5(input, isBase64: isBase64) }
        }
        ctx.setObject(md5Block, forKeyedSubscript: "__shioriNativeCryptoMd5" as NSString)

        let hmacBlock: @convention(block) (String, String, Bool, Bool) -> String = { key, data, isB64Key, isB64Data in
            Self.envelope {
                try CryptoBridge.hmacSha256(key: key, data: data, isBase64Key: isB64Key, isBase64Data: isB64Data)
            }
        }
        ctx.setObject(hmacBlock, forKeyedSubscript: "__shioriNativeCryptoHmacSha256" as NSString)

        let b64EncodeBlock: @convention(block) (String) -> String = { input in
            Self.envelope { CryptoBridge.base64Encode(input) }
        }
        ctx.setObject(b64EncodeBlock, forKeyedSubscript: "__shioriNativeCryptoBase64Encode" as NSString)

        let b64DecodeBlock: @convention(block) (String) -> String = { input in
            Self.envelope { try CryptoBridge.base64Decode(input) }
        }
        ctx.setObject(b64DecodeBlock, forKeyedSubscript: "__shioriNativeCryptoBase64Decode" as NSString)

        let aesDecryptBlock: @convention(block) (String, String, String, String) -> String = { cipher, key, iv, mode in
            Self.envelope {
                try CryptoBridge.aesDecrypt(ciphertextBase64: cipher, keyBase64: key, ivBase64: iv, mode: mode)
            }
        }
        ctx.setObject(aesDecryptBlock, forKeyedSubscript: "__shioriNativeCryptoAesDecrypt" as NSString)

        // Storage
        let storageGetBlock: @convention(block) (String) -> String = { [weak self] key in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { self.storageBridge.get(key) }
        }
        ctx.setObject(storageGetBlock, forKeyedSubscript: "__shioriNativeStorageGet" as NSString)

        let storageSetBlock: @convention(block) (String, String) -> String = { [weak self] key, value in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope {
                try self.storageBridge.set(key, value: value)
                return true
            }
        }
        ctx.setObject(storageSetBlock, forKeyedSubscript: "__shioriNativeStorageSet" as NSString)

        let storageRemoveBlock: @convention(block) (String) -> String = { [weak self] key in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope {
                try self.storageBridge.remove(key)
                return true
            }
        }
        ctx.setObject(storageRemoveBlock, forKeyedSubscript: "__shioriNativeStorageRemove" as NSString)

        let storageKeysBlock: @convention(block) () -> String = { [weak self] in
            guard let self else { return Self.failureEnvelope("Extension worker released.") }
            return Self.envelope { self.storageBridge.keys() }
        }
        ctx.setObject(storageKeysBlock, forKeyedSubscript: "__shioriNativeStorageKeys" as NSString)
    }

    // MARK: - State & Continuation Helpers

    private func setState(_ newState: ExtensionLifecycleState) {
        stateLock.lock()
        currentState = newState
        stateLock.unlock()
    }

    private func touchLastUsed() {
        stateLock.lock()
        lastUsedDate = Date()
        stateLock.unlock()
    }

    private func registerPendingInvocation(_ continuation: OnceContinuation<Data>) -> Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        let id = nextInvokeID
        nextInvokeID += 1
        pendingInvocations[id] = continuation
        return id
    }

    private func takePendingInvocation(id: Int) -> OnceContinuation<Data>? {
        stateLock.lock()
        let watchdog = invocationWatchdogs.removeValue(forKey: id)
        let cont = pendingInvocations.removeValue(forKey: id)
        stateLock.unlock()
        watchdog?.cancel()
        return cont
    }

    private func failAllPendingInvocations(with error: Error) {
        stateLock.lock()
        let pendings = Array(pendingInvocations.values)
        let watchdogs = Array(invocationWatchdogs.values)
        pendingInvocations.removeAll()
        invocationWatchdogs.removeAll()
        stateLock.unlock()

        for watchdog in watchdogs { watchdog.cancel() }
        for cont in pendings { cont.resume(throwing: error) }
    }

    private func completeInvocation(id: Int, resultJSON: String?, errorJSON: String?) {
        guard let cont = takePendingInvocation(id: id) else { return }

        if let errorJSON {
            let error = Self.decodeRuntimeError(fromJSON: errorJSON)
            if let challenge = httpBridge.lastRecordedChallenge {
                let isHTTP403Or503: Bool
                if case .jsException(let message, _, _) = error {
                    isHTTP403Or503 = Self.mentionsHTTPChallengeStatus(message)
                } else {
                    isHTTP403Or503 = false
                }
                if challenge.isExplicitChallenge || isHTTP403Or503 {
                    cont.resume(throwing: RuntimeError.challengeRequired(url: challenge.url, statusCode: challenge.statusCode))
                    return
                }
            }
            cont.resume(throwing: error)
            return
        }

        let payload = resultJSON ?? "null"
        cont.resume(returning: Data(payload.utf8))
    }

    private func storeTimer(id: Int, task: Task<Void, Never>) {
        stateLock.lock()
        activeTimers[id] = task
        stateLock.unlock()
    }

    private func removeTimer(id: Int) {
        stateLock.lock()
        activeTimers.removeValue(forKey: id)
        stateLock.unlock()
    }

    private func cancelTimer(id: Int) {
        stateLock.lock()
        let task = activeTimers.removeValue(forKey: id)
        stateLock.unlock()
        task?.cancel()
    }

    private func cancelActiveTimers() {
        stateLock.lock()
        let tasks = Array(activeTimers.values)
        activeTimers.removeAll()
        stateLock.unlock()
        for task in tasks { task.cancel() }
    }

    private func storeHTTPTask(_ task: Task<Void, Never>) {
        stateLock.lock()
        activeHTTPTasks.append(task)
        stateLock.unlock()
    }

    private func cancelActiveHTTPTasks() {
        stateLock.lock()
        let tasks = activeHTTPTasks
        activeHTTPTasks.removeAll()
        stateLock.unlock()
        for task in tasks { task.cancel() }
    }

    // MARK: - Error & JSON Envelope Helpers

    private struct JSErrorPayload: Decodable {
        let kind: String?
        let message: String
        let stack: String?
        let line: Int?
    }

    private static func parseJSException(_ exception: JSValue) -> RuntimeError {
        let message = exception.objectForKeyedSubscript("message")?.toString()
            ?? exception.toString()
            ?? "Unknown JavaScript error"
        let stackVal = exception.objectForKeyedSubscript("stack")
        let stack = (stackVal?.isUndefined == false && stackVal?.isNull == false) ? stackVal?.toString() : nil
        let lineVal = exception.objectForKeyedSubscript("line")
        let line = (lineVal?.isNumber == true) ? Int(lineVal!.toInt32()) : nil
        return .jsException(message: message, stack: stack, line: line)
    }

    private static func mentionsHTTPChallengeStatus(_ message: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)\bHTTP\s+(403|503)\b"#) else {
            return false
        }
        let range = NSRange(message.startIndex..<message.endIndex, in: message)
        return regex.firstMatch(in: message, range: range) != nil
    }

    private static func decodeRuntimeError(fromJSON json: String) -> RuntimeError {
        guard let data = json.data(using: .utf8),
              let payload = try? JSONDecoder().decode(JSErrorPayload.self, from: data) else {
            return .jsException(message: json, stack: nil, line: nil)
        }
        switch payload.kind {
        case "missingExport":
            return .missingExport(method: payload.message)
        case "networkBlocked":
            return .networkBlocked(reason: payload.message)
        case "resourceLimitExceeded":
            return .resourceLimitExceeded(payload.message)
        case "invalidBridgeArguments":
            return .invalidBridgeArguments(payload.message)
        default:
            return .jsException(message: payload.message, stack: payload.stack, line: payload.line)
        }
    }

    private static func errorEnvelopeJSON(_ error: Error) -> String {
        let kind: String
        let message: String
        if let runtimeError = error as? RuntimeError {
            switch runtimeError {
            case .networkBlocked(let reason):
                kind = "networkBlocked"
                message = reason
            case .resourceLimitExceeded(let detail):
                kind = "resourceLimitExceeded"
                message = detail
            case .invalidBridgeArguments(let detail):
                kind = "invalidBridgeArguments"
                message = detail
            case .missingExport(let method):
                kind = "missingExport"
                message = method
            default:
                kind = "jsException"
                message = runtimeError.localizedDescription
            }
        } else {
            kind = "jsException"
            message = error.localizedDescription
        }
        return jsonString(["ok": false, "kind": kind, "message": message])
    }

    private static func failureEnvelope(_ message: String, kind: String = "jsException") -> String {
        jsonString(["ok": false, "kind": kind, "message": message])
    }

    private struct SuccessEnvelope<Value: Encodable>: Encodable {
        let ok = true
        let value: Value
    }

    private static func envelope<T: Encodable>(_ body: () throws -> T) -> String {
        do {
            let value = try body()
            let data = try JSONEncoder().encode(SuccessEnvelope(value: value))
            return String(data: data, encoding: .utf8) ?? #"{"ok":true,"value":null}"#
        } catch {
            return errorEnvelopeJSON(error)
        }
    }

    private static func jsonString(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let string = String(data: data, encoding: .utf8) else {
            return #"{"ok":false,"kind":"jsException","message":"Failed to serialize JSON envelope."}"#
        }
        return string
    }
}
