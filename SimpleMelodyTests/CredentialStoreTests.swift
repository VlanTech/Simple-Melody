import XCTest
import Security

private final class TestCredentialVault: LLMCredentialVault, @unchecked Sendable {
    var value: String?
    var writeFails = false
    var removeFails = false
    var hidesWrittenValue = false
    var didWrite = false
    var readFails = false
    var reads = 0, writes = 0, removals = 0
    func read() throws -> String? {
        reads += 1
        if readFails { throw LLMCredentialError(status: -1) }
        return hidesWrittenValue && didWrite ? nil : value
    }
    func write(_ value: String) throws {
        writes += 1
        if writeFails { throw LLMCredentialError(status: -1) }
        self.value = value; didWrite = true
    }
    func remove() throws {
        removals += 1
        if removeFails { throw LLMCredentialError(status: -1) }
        value = nil
    }
}

private struct WaitingCredentialVault: LLMCredentialVault {
    let started: XCTestExpectation
    let resume: DispatchSemaphore
    func read() throws -> String? {
        started.fulfill()
        guard resume.wait(timeout: .now() + 5) == .success else { throw LLMCredentialError(status: -1) }
        return "synthetic-key"
    }
    func write(_ value: String) throws {}
    func remove() throws {}
}

final class CredentialStoreTests: XCTestCase {
    @available(*, deprecated, message: "The test uses the file-backed Keychain fixture API.")
    func testSystemKeychainRoundTripWithSyntheticIsolatedAccount() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".keychain")
        let password = Data(UUID().uuidString.utf8)
        var keychain: SecKeychain?
        let status = password.withUnsafeBytes {
            SecKeychainCreate(path.path, UInt32($0.count), $0.baseAddress, false, nil, &keychain)
        }
        XCTAssertEqual(status, errSecSuccess)
        let isolatedKeychain = try XCTUnwrap(keychain)
        defer { XCTAssertEqual(SecKeychainDelete(isolatedKeychain), errSecSuccess) }
        var vault = SystemLLMCredentialVault(service: "com.simplemelody.tests." + UUID().uuidString, account: "synthetic-fixture")
        vault.isolatedKeychain = isolatedKeychain
        defer { try? vault.remove() }
        XCTAssertNil(try vault.read())
        try vault.write("synthetic-first")
        XCTAssertEqual(try vault.read(), "synthetic-first")
        try vault.write("synthetic-updated")
        XCTAssertEqual(try vault.read(), "synthetic-updated")
        try vault.remove()
        XCTAssertNil(try vault.read())
    }

    private func fixture(_ body: (LLMAPIKeyStore, UserDefaults, TestCredentialVault) throws -> Void) throws {
        let name = "SimpleMelody.CredentialTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let vault = TestCredentialVault()
        try body(LLMAPIKeyStore(defaults: defaults, vault: vault), defaults, vault)
    }

    func testMigrationDeletesPlaintextOnlyAfterVerifiedWrite() throws {
        try fixture { store, defaults, vault in
            defaults.set("synthetic-old", forKey: LLMAPIKeyStore.storageKey)
            defaults.set("https://example.invalid/v1", forKey: LLMAPIKeyStore.baseURLKey)
            vault.writeFails = true
            XCTAssertThrowsError(try store.current())
            XCTAssertEqual(defaults.string(forKey: LLMAPIKeyStore.storageKey), "synthetic-old")
            vault.writeFails = false
            XCTAssertEqual(try store.current().apiKey, "synthetic-old")
            XCTAssertTrue(vault.didWrite)
            XCTAssertNil(defaults.object(forKey: LLMAPIKeyStore.storageKey))
            XCTAssertEqual(try store.current().baseURL, "https://example.invalid/v1")
        }
    }

    func testFailedReadbackRetainsLegacyKeyForRetry() throws {
        try fixture { store, defaults, vault in
            defaults.set("synthetic-old", forKey: LLMAPIKeyStore.storageKey)
            vault.hidesWrittenValue = true
            XCTAssertThrowsError(try store.current())
            XCTAssertNotNil(defaults.object(forKey: LLMAPIKeyStore.storageKey))
            vault.hidesWrittenValue = false
            XCTAssertEqual(try store.current().apiKey, "synthetic-old")
            XCTAssertNil(defaults.object(forKey: LLMAPIKeyStore.storageKey))
        }
    }

    func testExistingKeychainValueWinsOverStaleLegacyPreference() throws {
        try fixture { store, defaults, vault in
            defaults.set("synthetic-stale", forKey: LLMAPIKeyStore.storageKey)
            vault.value = "synthetic-new"
            XCTAssertEqual(try store.current().apiKey, "synthetic-new")
            XCTAssertNil(defaults.object(forKey: LLMAPIKeyStore.storageKey))
            XCTAssertEqual(vault.reads, 1)
            XCTAssertEqual(vault.writes, 0)
        }
    }

    func testOpeningAndSavingOrdinaryPreferencesNeverAccessesTheVaultOrMigrates() throws {
        try fixture { store, defaults, vault in
            defaults.set("synthetic-old", forKey: LLMAPIKeyStore.storageKey)
            vault.readFails = true
            for _ in 0..<12 {
                XCTAssertNil(store.cachedConnection())
                store.savePreferences(baseURL: "https://example.invalid", modelName: "fixture")
                XCTAssertEqual(store.preferences(), LLMConnection(baseURL: "https://example.invalid", modelName: "fixture", apiKey: ""))
            }
            XCTAssertEqual(vault.reads + vault.writes + vault.removals, 0)
            XCTAssertEqual(defaults.string(forKey: LLMAPIKeyStore.storageKey), "synthetic-old")
        }
    }

    func testVerifiedKeyIsReusedAcrossStoreCopiesAndReopenedSettings() throws {
        try fixture { store, _, vault in
            vault.value = "synthetic-key"
            let otherConsumer = store
            XCTAssertEqual(try store.current().apiKey, "synthetic-key")
            vault.readFails = true
            for _ in 0..<12 {
                XCTAssertEqual(otherConsumer.cachedConnection()?.apiKey, "synthetic-key")
                XCTAssertEqual(try otherConsumer.current().apiKey, "synthetic-key")
            }
            XCTAssertEqual(vault.reads, 1)
        }
    }

    func testConcurrentRequestsShareOneCredentialRead() async throws {
        let suite = "SimpleMelody.CredentialTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vault = TestCredentialVault()
        vault.value = "synthetic-key"
        let store = LLMAPIKeyStore(defaults: defaults, vault: vault)
        let connections = try await withThrowingTaskGroup(of: LLMConnection.self) { group in
            for _ in 0..<12 { group.addTask { try await store.loadAsync() } }
            var results: [LLMConnection] = []
            for try await connection in group { results.append(connection) }
            return results
        }
        XCTAssertEqual(connections.count, 12)
        XCTAssertTrue(connections.allSatisfy { $0.apiKey == "synthetic-key" })
        XCTAssertEqual(vault.reads, 1)
    }

    func testOrdinaryPreferencesRemainAccessibleWhileCredentialReadWaitsForAuthorization() async throws {
        let suite = "SimpleMelody.CredentialTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let started = expectation(description: "Credential read started")
        let preferencesReady = expectation(description: "Ordinary preferences do not wait for Keychain")
        let resume = DispatchSemaphore(value: 0)
        let store = LLMAPIKeyStore(defaults: defaults, vault: WaitingCredentialVault(started: started, resume: resume))
        let read = Task { try await store.loadAsync() }
        await fulfillment(of: [started], timeout: 2)
        let preferences = Task.detached {
            XCTAssertNil(store.cachedConnection())
            store.savePreferences(baseURL: "https://example.invalid", modelName: "fixture")
            XCTAssertEqual(store.preferences().modelName, "fixture")
            preferencesReady.fulfill()
        }
        await fulfillment(of: [preferencesReady], timeout: 1)
        resume.signal()
        await preferences.value
        let connection = try await read.value
        XCTAssertEqual(connection.apiKey, "synthetic-key")
    }

    func testDeniedReadIsNotCachedAndCanBeExplicitlyRetried() throws {
        try fixture { store, _, vault in
            vault.value = "synthetic-key"; vault.readFails = true
            XCTAssertThrowsError(try store.current())
            XCTAssertNil(store.cachedConnection())
            vault.readFails = false
            XCTAssertEqual(try store.current().apiKey, "synthetic-key")
            XCTAssertEqual(vault.reads, 2)
        }
    }

    func testSaveUpdatesSessionAndUnchangedKeyDoesNotTouchVaultAgain() throws {
        try fixture { store, _, vault in
            let connection = LLMConnection(baseURL: "https://example.invalid", modelName: "fixture", apiKey: "synthetic-key")
            try store.save(connection)
            XCTAssertEqual(store.cachedConnection(), connection)
            let operations = vault.reads + vault.writes + vault.removals
            vault.readFails = true; vault.writeFails = true
            try store.save(connection)
            XCTAssertEqual(vault.reads + vault.writes + vault.removals, operations)
        }
    }

    func testFailedReplacementAndClearDiscardPreviouslyCachedKey() throws {
        try fixture { store, _, vault in
            vault.value = "synthetic-old"
            _ = try store.current()
            vault.writeFails = true
            XCTAssertThrowsError(try store.save(LLMConnection(baseURL: "", modelName: "", apiKey: "synthetic-new")))
            XCTAssertNil(store.cachedConnection())
            _ = try store.current()
            vault.removeFails = true
            XCTAssertThrowsError(try store.clear())
            XCTAssertNil(store.cachedConnection())
            vault.removeFails = false
            try store.clear()
            XCTAssertEqual(store.cachedConnection(), .empty)
        }
    }

    func testSaveNeverPersistsNewKeyInPreferences() throws {
        try fixture { store, defaults, vault in
            let connection = LLMConnection(baseURL: "https://example.invalid", modelName: "", apiKey: "synthetic-new")
            try store.save(connection)
            XCTAssertEqual(try store.current(), connection)
            XCTAssertNil(defaults.object(forKey: LLMAPIKeyStore.storageKey))
            XCTAssertEqual(vault.value, "synthetic-new")
            XCTAssertEqual(defaults.string(forKey: LLMAPIKeyStore.baseURLKey), connection.baseURL)
        }
    }

    func testClearAttemptsBothStoresAndCanRetry() throws {
        try fixture { store, defaults, vault in
            vault.value = "synthetic-new"; vault.removeFails = true
            defaults.set("synthetic-old", forKey: LLMAPIKeyStore.storageKey)
            XCTAssertThrowsError(try store.clear())
            XCTAssertNil(defaults.object(forKey: LLMAPIKeyStore.storageKey))
            XCTAssertNotNil(vault.value)
            vault.removeFails = false
            try store.clear()
            XCTAssertNil(vault.value)
            XCTAssertEqual(try store.current(), .empty)
        }
    }
}
