import Foundation
import CryptoKit
import Synchronization
import Testing
import CircuiteFoundation
import PEXCore
import PEXNative
import PEXParsers
import PEXPersistence
import PEXRuntime
import SignoffToolSupport
@testable import PEXAdapters

@Suite("Actual routed Native execution and retained standard artifacts", .timeLimit(.minutes(1)))
struct NativeRoutedPEXRuntimeTests {
    @Test func publicAllCornerCalculationRetainsRawInputsResultsAndSPEFPinIdentity() async throws {
        let f = try RoutedPreparationFixture(viaOnly: true, allCorners: true)
        defer { cleanup(f) }
        let result = try await DefaultPEXEngine.withDefaults().run(f.request())
        #expect(result.status == .success)
        #expect(Set(result.cornerResults.map(\.cornerID)) == Set(["nominal", "min", "max"]))
        let resolver = try PEXArtifactResolver(manifestURL: result.manifestURL)
        for corner in result.cornerResults {
            let ir = try #require(corner.ir)
            #expect(ir.elements.contains { $0.kind == .resistor && $0.value > 0 })
            #expect(ir.elements.contains { $0.kind == .capacitor && $0.value > 0 })
            let rawInput = try evidence(NativeRoutedPEXInput.self, file: NativeRoutedPEXExecutionEvidence.inputFileName,
                corner: corner.cornerID, resolver: resolver)
            let rawResult = try evidence(NativeRoutedPEXResult.self, file: NativeRoutedPEXExecutionEvidence.resultFileName,
                corner: corner.cornerID, resolver: resolver)
            let source = try evidence(NativeRoutedPEXExecutionEvidence.self, file: NativeRoutedPEXExecutionEvidence.sourceFileName,
                corner: corner.cornerID, resolver: resolver)
            #expect(rawInput.defArtifactID == f.def.id && rawResult.ir == ir)
            #expect(rawResult.selection == source.model.selection)
            #expect(source.sourceJoin.sourceNetlistArtifactID == f.netlist.id && source.sourceJoin.instanceCount == 1)
            #expect(source.requestedCornerIDs == ["nominal", "min", "max"])
            #expect(source.executionIdentity.producer.version == "3.1.0")
            let expectedEnvironment = try ContentDigest(algorithm: .sha256,
                hexadecimalValue: SHA256.hash(data: Data("routedOpenRCXV1:pinned-openrcx-v1-lef-res-overcell-false".utf8))
                    .map { String(format: "%02x", $0) }.joined())
            #expect(source.executionIdentity.environment.environmentDigest == expectedEnvironment)
            let record = try #require(resolver.records(kind: .spefRoundTrip, cornerID: corner.cornerID, availability: .available).first)
            let url = try resolver.validatedURL(for: record)
            let text = try String(contentsOf: url, encoding: .utf8)
            var lexer = SPEFLexer(source: text)
            let tree = try SPEFParser().parse(tokens: lexer.tokenize())
            #expect(tree.nets.flatMap(\.connections).filter { $0.type == .instancePin }.count == 1)
            let replay = try SPEFPEXParser().parse(.init(format: .spef, fileURLs: [url]), context: .init(
                cornerID: corner.cornerID, runID: result.runID, topCell: "top", technology: nil, options: .default))
            #expect(Set(replay.nets.flatMap(\.nodes)) == Set(ir.nets.flatMap(\.nodes)))
            #expect(replay.elements.count == ir.elements.count)
            var remaining = replay.elements
            for original in ir.elements {
                // Standard element ordinals are format-local. Preserve every operator
                // by kind, exact scoped endpoints and multiplicity, not its opaque ID.
                // The twelve-digit decimal writer has a separate representation bound.
                let decimalQuantum = original.value == 0 ? 0 : pow(10, floor(log10(abs(original.value))) - 11)
                let index = try #require(remaining.firstIndex { actual in
                    actual.kind == original.kind && actual.nodeA == original.nodeA && actual.nodeB == original.nodeB
                        && abs(actual.value - original.value) <= decimalQuantum / 2
                            + 8 * max(actual.value.ulp, original.value.ulp)
                })
                remaining.remove(at: index)
            }
            #expect(remaining.isEmpty)
        }
        let store = PEXArtifactStore(workspace: .init(baseURL: f.root, runID: result.runID))
        let loaded = try store.loadResult()
        #expect(loaded.cornerResults.map(\.ir) == result.cornerResults.map(\.ir))
        #expect(try store.loadRequest().sourceNetlistFormat == .verilog)
    }

    @Test func actualRewiredForeignAndIncompleteStructuralSourceCannotPassNameCoverage() throws {
        let original = "module \\top (\\input ); input \\input ; wire \\signal ; assign \\signal = \\input ; \\CELL \\U2 (.\\A (\\signal )); endmodule\n"
        for changed in [
            original.replacingOccurrences(of: "wire \\signal ;", with: "wire \\signal ; wire \\other ;")
                .replacingOccurrences(of: ".\\A (\\signal )", with: ".\\A (\\other )"),
            original.replacingOccurrences(of: "\\CELL \\U2", with: "\\FOREIGN \\U2"),
            original.replacingOccurrences(of: ".\\A (\\signal )", with: ".\\MISSING (\\signal )")
        ] {
            let f = try RoutedPreparationFixture(netlistOverride: changed)
            defer { cleanup(f) }
            do {
                _ = try DefaultNativeRoutedPEXInputPreparer().prepare(context: f.context(), requiredCornerIDs: ["nominal"])
                Issue.record("A structurally different source passed exact DEF joining")
            } catch let error as NativeRoutedPEXPreparationError {
                guard case .sourceMismatch = error else { Issue.record("Wrong source refusal: \(error)"); continue }
            } catch {
                Issue.record("Unexpected fixture or preparation failure: \(error)")
            }
        }
    }

    @Test func decoderLogicalStorageCancellationAndCumulativeHostBudgetRemainExplicit() throws {
        let f = try RoutedPreparationFixture()
        defer { cleanup(f) }
        let bytes = try Data(contentsOf: f.netlistURL)
        let preparer = DefaultNativeRoutedPEXInputPreparer()
        let tiny = NativeRoutedPEXPreparationLimits(maximumSourceBytes: 16000000, maximumTotalSourceBytes: 64000000,
            maximumRecords: 100000, maximumStringBytes: 1000000, maximumWorkVisits: 100000000,
            maximumNetlistManagedStorageBytes: 1, maximumNetlistAllocationBytes: 128000000)
        var bounded = NativeRoutedPEXPreparationBudget(limits: tiny)
        #expect(throws: NativeRoutedPEXPreparationError.limitExceeded("netlistManagedStorageBytes")) {
            _ = try preparer.decodeSource(bytes, top: "top", limits: tiny, budget: &bounded, isCancelled: { false })
        }
        let polling = Mutex(0)
        var cancelled = NativeRoutedPEXPreparationBudget(limits: f.configuration.preparationLimits)
        #expect(throws: NativeRoutedPEXPreparationError.cancelled) {
            _ = try preparer.decodeSource(bytes, top: "top", limits: f.configuration.preparationLimits,
                budget: &cancelled, isCancelled: {
                    polling.withLock { count in count += 1; return count >= 3 }
                })
        }
        #expect(polling.withLock { $0 } >= 3)
        var cumulative = NativeRoutedPEXPreparationBudget(limits: f.configuration.preparationLimits)
        let before = cumulative.remainingWorkVisits
        _ = try preparer.decodeSource(bytes, top: "top", limits: f.configuration.preparationLimits,
            budget: &cumulative, isCancelled: { false })
        #expect(cumulative.remainingWorkVisits < before)
        try cumulative.visit(cumulative.remainingWorkVisits)
        #expect(throws: NativeRoutedPEXPreparationError.limitExceeded("workVisits")) {
            _ = try preparer.decodeSource(bytes, top: "top", limits: f.configuration.preparationLimits,
                budget: &cumulative, isCancelled: { false })
        }
    }

    @Test func cancelledRunRetriesCapturedVerilogSourcesAfterOriginalDeletionAndRejectsTamper() async throws {
        let f = try RoutedPreparationFixture()
        defer { cleanup(f) }
        let engine = DefaultPEXEngine.withDefaults()
        let failed = try await engine.run(f.request(), cancellationCheck: { true })
        #expect(failed.status == .failed)
        let store = PEXArtifactStore(workspace: .init(baseURL: f.root, runID: failed.runID))
        let captured = try store.loadRequest()
        #expect(captured.nativeInput?.configurationKind == .routedOpenRCXV1 && captured.sourceNetlistFormat == .verilog)
        try f.removeOriginals()
        let resumed = try await engine.retryFailedCorners(captured, from: store.loadResult())
        #expect(resumed.status == .success && resumed.requestHash == failed.requestHash)
        #expect(resumed.cornerResults.first?.ir != nil)
        let child = PEXArtifactStore(workspace: .init(baseURL: f.root, runID: resumed.runID))
        let childRequest = try child.loadRequest()
        let input = try #require(childRequest.nativeInput?.calibrations.first)
        try Data("tampered retained source".utf8).write(to: input.url)
        #expect(throws: PEXError.self) { _ = try child.loadRequest() }
    }

    @Test func executableCLIUsesExplicitVerilogAndReloadsActualRoutedArtifacts() async throws {
        let f = try RoutedPreparationFixture(allCorners: true)
        defer { cleanup(f) }
        let technology = f.root.appending(path: "technology.json"), reference = f.root.appending(path: "reference.json")
        try JSONEncoder().encode(f.context().technology).write(to: technology)
        try JSONEncoder().encode(try #require(f.context().nativeInput)).write(to: reference)
        let runner = TimedProcessRunner(timeoutSeconds: 30, maximumOutputByteCount: 4 * 1024 * 1024, cleanupTimeoutSeconds: 5)
        let output = try await runner.run(executableURL: cliExecutable(), arguments: ["extract", "--layout", f.defURL.path,
            "--netlist", f.netlistURL.path, "--source-netlist-format", "verilog", "--top-cell", "top",
            "--technology", technology.path, "--native-input", reference.path, "--backend", "native",
            "--corner", "nominal", "--corner", "min", "--corner", "max", "--out", f.root.appending(path: "cli-runs").path, "--json"])
        #expect(output.exitCode == 0, "\(output.standardError)\n\(output.standardOutput)")
        let json = try #require(try JSONSerialization.jsonObject(with: output.standardOutputData) as? [String: Any])
        let manifest = try #require((json["manifestURL"] as? String).flatMap(URL.init(string:)))
        let resolver = try PEXArtifactResolver(manifestURL: manifest)
        #expect(resolver.manifest.status == .success && resolver.manifest.corners.count == 3)
        try f.removeOriginals()
        let workspace = PEXRunWorkspace(baseURL: manifest.deletingLastPathComponent().deletingLastPathComponent(), runID: resolver.manifest.runID)
        let store = PEXArtifactStore(workspace: workspace)
        #expect(try store.loadRequest().sourceNetlistFormat == .verilog)
        #expect(try store.loadResult().status == .success)
        #expect(resolver.records(kind: .spefRoundTrip, availability: .available).count == 3)
    }

    private func evidence<Value: Decodable>(_ type: Value.Type, file: String, corner: PEXCornerID,
        resolver: PEXArtifactResolver) throws -> Value {
        let record = try #require(resolver.records(kind: .processEvidence, cornerID: corner, availability: .available)
            .first { $0.declaration.relativePath.stringValue.hasSuffix(file) })
        return try JSONDecoder().decode(type, from: Data(contentsOf: resolver.validatedURL(for: record)))
    }
    private func cliExecutable() throws -> URL {
        var directory = Bundle.module.bundleURL.deletingLastPathComponent()
        for _ in 0..<5 {
            let candidate = directory.appending(path: "pexengine")
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
            directory.deleteLastPathComponent()
        }
        throw PEXError.invalidInput("The built pexengine executable is required for routed CLI verification")
    }
    private func cleanup(_ f: RoutedPreparationFixture) {
        do { try f.remove() }
        catch { Issue.record("Routed runtime fixture cleanup failed: \(error)") }
    }
}
