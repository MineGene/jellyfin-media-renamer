import Foundation
import Testing

@testable import RenamerCore

struct TokenStoreTests {
    @Test(arguments: [
        ("abc.def", "abc.def"),
        ("  abc.def\n", "abc.def"),
        ("Bearer abc.def", "abc.def"),
        ("bearer   abc.def ", "abc.def"),
    ])
    func normalizes(_ input: String, _ expected: String) {
        #expect(TokenStore.normalized(input) == expected)
    }

    @Test(arguments: ["", "   ", "\n", "Bearer "])
    func rejectsEmpty(_ input: String) {
        #expect(TokenStore.normalized(input) == nil)
    }

    @Test func savesReadsReplacesAndRemoves() throws {
        let store = TokenStore(service: "test.\(UUID().uuidString)", account: "TMDB")
        defer { try? store.remove() }
        #expect(try store.read() == nil)
        #expect(!store.hasToken)
        try store.save(" first ")
        #expect(try store.read() == "first")
        #expect(store.hasToken)
        try store.save("Bearer second")
        #expect(try store.read() == "second")
        try store.remove()
        #expect(try store.read() == nil)
        #expect(!store.hasToken)
        try store.remove()
    }

    @Test func refusesEmptyToken() {
        let store = TokenStore(service: "test.\(UUID().uuidString)", account: "TMDB")
        #expect(throws: TokenStore.Failure.empty) { try store.save("  ") }
        #expect(!store.hasToken)
    }
}
