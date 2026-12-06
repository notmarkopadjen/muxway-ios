import MuxwayClient
import MuxwayProtocol
import MuxwayShared
import XCTest
@testable import Muxway

/// s15: the Keychain item is this device's only and does not sync, and nothing of a token is
/// in the preferences.
final class VaultTests: XCTestCase {
    private let hub = "uitest0001"
    private let secret = "vault-test-token-0123456789"

    override func tearDown() {
        Vault.delete(hub: hub)
        UserDefaults.standard.removePersistentDomain(forName: "muxway.vaulttests")
    }

    func testATokenIsKeptForThisDeviceOnlyAndNeverSynchronised() throws {
        try Vault.save(hub: hub, token: secret)
        XCTAssertEqual(Vault.token(hub: hub), secret)
        let attributes = try XCTUnwrap(Vault.attributes(hub: hub))
        XCTAssertTrue(attributes.thisDeviceOnly, "accessible is \(attributes.accessible)")
        XCTAssertFalse(attributes.synchronizable)
    }

    func testSavingAgainReplacesAndDeletingRemoves() throws {
        try Vault.save(hub: hub, token: secret)
        try Vault.save(hub: hub, token: "another-token")
        XCTAssertEqual(Vault.token(hub: hub), "another-token")
        Vault.delete(hub: hub)
        XCTAssertNil(Vault.token(hub: hub))
        XCTAssertFalse(Vault.has(hub: hub))
    }

    @MainActor
    func testNothingOfATokenReachesThePreferences() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "muxway.vaulttests"))
        let store = DefaultsStore(defaults)
        let model = AppModel(tokens: KeychainTokens(), store: store, debug: true, model: "iPhone", userAgent: "muxway-ios/test", transport: FixtureHub())
        XCTAssertNil(model.saveHub(id: nil, name: "home", url: FixtureHub.url, token: secret))
        let id = try XCTUnwrap(model.settings.hubs.first?.id)
        defer { Vault.delete(hub: id) }
        XCTAssertEqual(Vault.token(hub: id), secret)
        XCTAssertTrue(Vault.attributes(hub: id)?.thisDeviceOnly == true)
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix("muxway.") {
            XCTAssertFalse("\(value)".contains(secret), key)
        }
        // And nothing of it in the app's container.
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let files = FileManager.default.enumerator(at: home, includingPropertiesForKeys: [.isRegularFileKey])
        var searched = 0
        while let url = files?.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                  let data = try? Data(contentsOf: url), data.count < 4_000_000 else { continue }
            searched += 1
            XCTAssertNil(data.range(of: Data(secret.utf8)), url.lastPathComponent)
        }
        XCTAssertGreaterThan(searched, 0)
    }
}
