import Testing
@testable import VHDLModelChecker

/// Test suite for ``VerificationStore``.
@Suite
struct VerificationStoreTests {
    /// Test comparable.
    @Test
    func testComparable() {
        #expect(VerificationStore.inMemory < VerificationStore.sqlite)
        #expect(!(VerificationStore.sqlite < VerificationStore.inMemory))
    }
}
