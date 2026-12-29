import Foundation
import Testing
import PEXTestSupport
@testable import PEXCore

@Suite("PEX evidence packet fixture")
struct PEXEvidencePacketFixtureTests {
    @Test func currentFixtureDecodesAndRoundTrips() throws {
        let fixtureURL = try #require(
            Bundle.module.url(forResource: "pex-evidence-packet-v4", withExtension: "json")
        )
        let data = try Data(contentsOf: fixtureURL)
        let packet = try JSONDecoder().decode(PEXEvidencePacket.self, from: data)

        #expect(try PEXProposalScanner.proposalPaths(in: data).isEmpty)
        #expect(packet.schemaVersion == PEXEvidencePacket.currentSchemaVersion)
        #expect(!packet.inputs.isEmpty)
        #expect(!packet.diagnostics.isEmpty)
        #expect(!packet.failureClassifications.isEmpty)
        #expect(!packet.relatedEvidenceIDs.isEmpty)

        let encoded = try JSONEncoder().encode(packet)
        let roundTripped = try JSONDecoder().decode(PEXEvidencePacket.self, from: encoded)
        #expect(roundTripped == packet)
    }

    @Test func proposalEraFixtureIsRejected() throws {
        let fixtureURL = try #require(
            Bundle.module.url(forResource: "pex-evidence-packet-v3", withExtension: "json")
        )
        let data = try Data(contentsOf: fixtureURL)

        let proposalPaths = try PEXProposalScanner.proposalPaths(in: data)
        #expect(proposalPaths.contains("$.decisionHints"))
        #expect(proposalPaths.contains("$.diagnostics[0].suggestedActions"))
        #expect {
            _ = try JSONDecoder().decode(PEXEvidencePacket.self, from: data)
        } throws: { error in
            guard case DecodingError.dataCorrupted(let context) = error else { return false }
            return context.codingPath.last?.stringValue == "schemaVersion"
        }
    }
}
