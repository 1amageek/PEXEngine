import CryptoKit
import Foundation
import Testing
@testable import PEXCLICore
@testable import PEXCore
import PEXEngine
import PEXTestSupport

@Suite("PEX tool responsibility boundary")
struct PEXResponsibilityBoundaryTests {
    @Test func failingSPEFCorpusReportsFactsWithoutProposals() async throws {
        let directory = try makeDirectory("corpus")
        defer { removeDirectory(directory) }
        let manifestURL = try writeFailingCorpus(in: directory)
        let reportURL = directory.appending(path: "report.json")
        let packetURL = directory.appending(path: "packet.json")

        let passed = try await ParseCorpusCommand(arguments: [
            "--manifest", manifestURL.path, "--out", reportURL.path,
        ]).run()
        #expect(!passed)
        let reportData = try Data(contentsOf: reportURL)
        #expect(try PEXProposalScanner.proposalPaths(in: reportData).isEmpty)

        let report = try JSONDecoder().decode(SPEFCorpus.Report.self, from: reportData)
        let failures = report.caseResults.flatMap(\.failures)
        let malformed = try #require(failures.first { $0.code == "parse_failed" })
        #expect(malformed.message.contains("malformed.spef"))
        let bound = try #require(failures.first { $0.code == "total_ground_cap_mismatch" })
        #expect(bound.observedDouble == 2e-15)
        #expect(bound.expectedDouble == 3e-15)
        #expect(bound.tolerance == 1e-18)

        #expect(try await EvidencePacketFromCorpusReportCommand(arguments: [
            "--report", reportURL.path, "--out", packetURL.path,
        ]).run())
        let packetData = try Data(contentsOf: packetURL)
        #expect(try PEXProposalScanner.proposalPaths(in: packetData).isEmpty)
        let packet = try JSONDecoder().decode(PEXEvidencePacket.self, from: packetData)
        #expect(packet.diagnostics.contains {
            $0.category == "physical_bound_mismatch" && $0.observedValue == 2e-15
                && $0.expectedValue == 3e-15 && $0.tolerance == 1e-18
        })
        #expect(packet.diagnostics.contains { $0.category == "parse_failure" })
    }

    @Test func failingExtractorEvidenceReportsFactsWithoutProposals() async throws {
        let directory = try makeDirectory("extractor")
        defer { removeDirectory(directory) }
        let reportURL = directory.appending(path: "report.json")
        let packetURL = directory.appending(path: "packet.json")
        let auditURL = directory.appending(path: "audit.json")
        try JSONEncoder().encode(makeFailingExtractorReport()).write(to: reportURL)

        #expect(try await EvidencePacketFromExtractorReportCommand(arguments: [
            "--report", reportURL.path, "--out", packetURL.path,
        ]).run())
        let packetData = try Data(contentsOf: packetURL)
        #expect(try PEXProposalScanner.proposalPaths(in: packetData).isEmpty)
        let packet = try JSONDecoder().decode(PEXEvidencePacket.self, from: packetData)
        #expect(packet.diagnostics.contains {
            $0.caseID == "plate" && $0.observedValue == 1.4e-15
                && $0.expectedValue == 4.2e-15 && $0.tolerance == 2e-16
        })
        #expect(packet.failureClassifications.contains { $0.failureClass == .physicalBoundMismatch })

        let auditPassed = try await AuditExtractorPhysicalBoundsCommand(arguments: [
            "--report", reportURL.path, "--out", auditURL.path,
        ]).run()
        #expect(!auditPassed)
        let auditData = try Data(contentsOf: auditURL)
        #expect(try PEXProposalScanner.proposalPaths(in: auditData).isEmpty)
        let audit = try JSONDecoder().decode(PEXExternalExtractorPhysicalBoundsAudit.self, from: auditData)
        #expect(audit.diagnostics.contains {
            $0.code == "physical_bound_failed" && $0.metricID == "totalGroundCapF"
                && $0.observed == 1.4e-15 && $0.expected == 4.2e-15 && $0.tolerance == 2e-16
        })
    }

    @Test func exceededComparisonLimitsAreFacts() throws {
        let directory = try makeDirectory("compare")
        defer { removeDirectory(directory) }
        let baselineURL = directory.appending(path: "baseline.json")
        let candidateURL = directory.appending(path: "candidate.json")
        let reportURL = directory.appending(path: "report.json")
        try JSONEncoder().encode(makeIR(capacitanceF: 1e-15)).write(to: baselineURL)
        try JSONEncoder().encode(makeIR(capacitanceF: 3e-15)).write(to: candidateURL)

        let report = try CompareIRCommand(arguments: [
            "--baseline", baselineURL.path, "--candidate", candidateURL.path,
            "--report", reportURL.path, "--cap-abs-tolerance-f", "5e-16",
        ]).compare()

        #expect(report.status == "failed")
        let violation = try #require(report.violations.first)
        #expect(report.violations.count == 1)
        #expect(violation.kind == "capacitance_absolute_regression")
        #expect(violation.netName == "out")
        #expect(violation.limit == 5e-16)
        #expect(abs(try #require(violation.observed) - 2e-15) < 1e-24)
        #expect(try PEXProposalScanner.proposalPaths(in: Data(contentsOf: reportURL)).isEmpty)
    }

    @Test func malformedSPEFNamesItsDefect() throws {
        let directory = try makeDirectory("malformed")
        defer { removeDirectory(directory) }
        let manifestURL = try writeFailingCorpus(in: directory)

        let report = try ParseCorpusCommand(arguments: ["--manifest", manifestURL.path]).buildReport()
        let result = try #require(report.caseResults.first { $0.fileName == "malformed.spef" })
        #expect(result.failures.map(\.code) == ["parse_failed"])
        let failure = try #require(result.failures.first)
        #expect(failure.category == "parse_failure")
        #expect(failure.message.hasPrefix("SPEF parse failed for malformed.spef: "))

        #expect {
            _ = try ParseCorpusCommand(arguments: [])
        } throws: { error in
            String(describing: error).contains("--manifest")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func removedMetricRecoveryCommandIsUnknown() throws {
        let process = Process()
        let standardError = Pipe()
        process.executableURL = try commandLineToolURL()
        process.arguments = ["metric-recovery-objective", "--summary", "summary.json", "--json"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = standardError
        try process.run()
        let message = String(decoding: standardError.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()

        #expect(process.terminationReason == .exit)
        #expect(process.terminationStatus == 1)
        #expect(message.contains("unknown command 'metric-recovery-objective'"))
    }

    @Test func persistedFormatsRejectProposalEraSchemas() throws {
        let directory = try makeDirectory("schemas")
        defer { removeDirectory(directory) }
        let corpusReport = try ParseCorpusCommand(arguments: [
            "--manifest", writeFailingCorpus(in: directory).path,
        ]).buildReport()
        let packet = SPEFCorpusEvidencePacketBuilder().build(report: corpusReport)
        let audit = PEXExternalExtractorPhysicalBoundsAuditor().audit(report: makeFailingExtractorReport())

        try expectPreviousSchemaRejected(corpusReport, current: 4)
        try expectPreviousSchemaRejected(packet, current: 4)
        try expectPreviousSchemaRejected(audit, current: 2)
    }

    private func expectPreviousSchemaRejected<Value: Codable>(_ value: Value, current: Int) throws {
        let data = try JSONEncoder().encode(value)
        _ = try JSONDecoder().decode(Value.self, from: data)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["schemaVersion"] as? Int == current)
        object["schemaVersion"] = current - 1
        let previous = try JSONSerialization.data(withJSONObject: object)
        #expect {
            _ = try JSONDecoder().decode(Value.self, from: previous)
        } throws: { error in
            guard case DecodingError.dataCorrupted(let context) = error else { return false }
            return context.codingPath.last?.stringValue == "schemaVersion"
        }
    }

    /// Identifies the test bundle, which is built next to the command-line tool.
    private final class TestBundleMarker {}

    private func commandLineToolURL() throws -> URL {
        let bundle = Bundle(for: TestBundleMarker.self)
        try #require(bundle.bundleURL.pathExtension == "xctest")
        let url = bundle.bundleURL.deletingLastPathComponent().appending(path: "pexengine")
        try #require(FileManager.default.isExecutableFile(atPath: url.path))
        return url
    }

    private func writeFailingCorpus(in directory: URL) throws -> URL {
        let boundData = Data("""
        *SPEF "IEEE 1481-1998"
        *DESIGN "top"
        *DIVIDER /
        *DELIMITER :
        *BUS_DELIMITER [ ]
        *T_UNIT 1 NS
        *C_UNIT 1 FF
        *R_UNIT 1 OHM
        *L_UNIT 1 HENRY
        *D_NET out 2
        *CAP
        1 out 2
        *END
        """.utf8)
        let malformedData = Data("*SPEF \"IEEE 1481-1998\"\n*DESIGN \"bad\"\n".utf8)
        try boundData.write(to: directory.appending(path: "bound.spef"))
        try malformedData.write(to: directory.appending(path: "malformed.spef"))
        let manifest = SPEFCorpus.Manifest(
            schemaVersion: 1,
            sourceRepository: "local",
            pinnedCommit: "local",
            sourceDirectory: "local",
            license: "test",
            fixtures: [
                fixture("bound.spef", design: "top", data: boundData, counts: (1, 0, 1), capacitanceF: 3e-15),
                fixture("malformed.spef", design: "bad", data: malformedData, counts: (0, 0, 0), capacitanceF: 0),
            ]
        )
        let url = directory.appending(path: "fixture-manifest.json")
        try JSONEncoder().encode(manifest).write(to: url)
        return url
    }

    private func fixture(
        _ name: String,
        design: String,
        data: Data,
        counts: (nets: Int, connections: Int, capacitors: Int),
        capacitanceF: Double
    ) -> SPEFCorpus.Fixture {
        SPEFCorpus.Fixture(
            fileName: name,
            sourcePath: "local/\(name)",
            gitBlobSHA: "local",
            sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
            byteCount: data.count,
            designName: design,
            coverageTags: ["pex.negative"],
            parseSummary: SPEFCorpus.ParseSummary(
                nameMapCount: 0,
                portCount: 0,
                netCount: counts.nets,
                connectionCount: counts.connections,
                capacitorCount: counts.capacitors,
                resistorCount: 0
            ),
            loweredSummary: SPEFCorpus.LoweredSummary(
                netCount: counts.nets,
                elementCount: counts.capacitors,
                capacitorElementCount: counts.capacitors,
                couplingElementCount: 0,
                resistorElementCount: 0,
                totalGroundCapF: capacitanceF,
                totalCouplingCapF: 0,
                totalResistanceOhm: 0,
                capTolerance: 1e-18
            )
        )
    }

    private func makeFailingExtractorReport() -> PEXExternalExtractorCorpusReport {
        PEXExternalExtractorCorpusReport(
            corpusSpec: "corpus.json",
            extractorBackendID: "magic",
            status: "failed",
            summary: PEXExternalExtractorCorpusReport.Summary(
                caseCount: 1,
                passedCaseCount: 0,
                failedCaseCount: 1,
                passRate: 0,
                coverageTagCounts: ["pex.magic": 1, "pex.physical-value": 1, "pex.ground-cap": 1],
                totalGroundCapF: 1.4e-15,
                totalCouplingCapF: 0,
                totalCapacitanceF: 1.4e-15,
                totalResistanceOhm: 0,
                totalNetCount: 1,
                totalElementCount: 1
            ),
            evaluation: PEXExternalExtractorCorpusReport.Evaluation(
                policy: PEXExternalExtractorCorpusReport.Policy(
                    requiredCoverageTags: ["pex.magic"],
                    minimumPassRate: 1
                ),
                failures: [
                    PEXExternalExtractorCorpusReport.EvaluationFailure(
                        code: "case_failure",
                        caseID: "plate",
                        failureCode: "ground_cap_out_of_tolerance"
                    ),
                ]
            ),
            cases: [
                PEXExternalExtractorCorpusReport.CaseResult(
                    caseID: "plate",
                    status: "failed",
                    corner: "tt",
                    coverageTags: ["pex.magic", "pex.physical-value", "pex.ground-cap"],
                    totalGroundCapF: 1.4e-15,
                    expectedGroundCapF: 4.2e-15,
                    groundCapToleranceF: 2e-16,
                    failures: [
                        PEXExternalExtractorCorpusReport.CaseFailure(
                            code: "ground_cap_out_of_tolerance",
                            metric: "totalGroundCapF",
                            expected: 4.2e-15,
                            observed: 1.4e-15,
                            tolerance: 2e-16
                        ),
                    ]
                ),
            ]
        )
    }

    private func makeIR(capacitanceF: Double) -> ParasiticIR {
        let net = NetName("out")
        let node = NodeName("out_1")
        return ParasiticIR(
            version: ParasiticIR.currentVersion,
            cornerID: "tt",
            units: .canonical,
            nets: [
                ParasiticNet(
                    name: net,
                    nodes: [ParasiticNode(name: node, kind: .internal, instancePath: nil, coordinate: nil)],
                    totalGroundCapF: capacitanceF,
                    totalCouplingCapF: 0,
                    totalResistanceOhm: 0
                ),
            ],
            elements: [
                ParasiticElement(
                    id: "out_C",
                    kind: .capacitor,
                    nodeA: NodeRef(netName: net, nodeName: node),
                    nodeB: nil,
                    value: capacitanceF,
                    source: .extracted
                ),
            ],
            metadata: [:]
        )
    }

    private func removeDirectory(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Failed to remove \(url.path): \(error)")
        }
    }

    private func makeDirectory(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "pex-boundary-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
