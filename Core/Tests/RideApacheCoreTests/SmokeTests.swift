import Testing
@testable import RideApacheCore

@Test func coreVersion() { #expect(RideApacheCore.version == "0.1.0") }
