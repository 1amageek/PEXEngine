import Foundation
import Testing
import PEXAdapters

@Suite(.timeLimit(.minutes(1)))
struct NativeRoutedPEXSupplyJoinTests {
    private let supplyMaster = """
    MACRO TAP
      CLASS CORE WELLTAP ;
      ORIGIN 0 0 ;
      SIZE 1 BY 1 ;
      PIN P
        DIRECTION INOUT ;
        USE POWER ;
      END P
      PIN G
        DIRECTION INOUT ;
        USE GROUND ;
      END G
    END TAP

    """

    @Test func explicitSupplyOnlyInstancePreservesSignalJoin() throws {
        try check()
    }

    @Test(arguments: [
        ("P (\\vdd )", "P (\\vss )"),
        (", .\\G (\\vss )", ""),
        (".\\G (\\vss )", ".\\X (\\vss )"),
        ("( T G )", ""),
        ("( T G )", "( * G )"),
        ("USE GROUND", "USE POWER"),
        ("wire \\vss ;", "wire \\vss ; assign \\vss = \\vdd ;"),
        ("wire \\vss ;", "wire \\vss ; assign \\vss = \\signal ;")
    ])
    func rejectsIncompleteOrConflictingSupplies(find: String, replacement: String) throws {
        do {
            try check(replacing: find, with: replacement)
            Issue.record("Accepted inconsistent supply connections")
        } catch let error as NativeRoutedPEXPreparationError {
            guard case .sourceMismatch = error else {
                Issue.record("Unexpected preparation error \(error)")
                return
            }
        }
    }

    private func check(replacing find: String? = nil, with replacement: String = "") throws {
        let base = try RoutedPreparationFixture()
        let originalDEF = try String(contentsOf: base.defURL, encoding: .utf8)
        let originalSource = try String(contentsOf: base.netlistURL, encoding: .utf8)
        try base.remove()
        let supplies = """
        SPECIALNETS 2 ;
        - vdd ( T P ) + USE POWER + ROUTED li1 200 ( 500 4000 ) ( 2300 4000 ) ;
        - vss ( T G ) + USE GROUND + ROUTED li1 200 ( 500 5000 ) ( 2300 5000 ) ;
        END SPECIALNETS
        NETS 1 ;
        """
        var layout = originalDEF
            .replacingOccurrences(of: "COMPONENTS 1 ;", with: "COMPONENTS 2 ;\n- T TAP + PLACED ( 1000 4000 ) N ;")
            .replacingOccurrences(of: "NETS 1 ;", with: supplies)
        var source = originalSource
            .replacingOccurrences(of: "wire \\signal ;", with: "wire \\signal ; wire \\vdd ; wire \\vss ;")
            .replacingOccurrences(of: "endmodule", with: "\\TAP \\T (.\\P (\\vdd ), .\\G (\\vss )); endmodule")
        if let find {
            try #require(layout.contains(find) != source.contains(find))
            layout = layout.replacingOccurrences(of: find, with: replacement)
            source = source.replacingOccurrences(of: find, with: replacement)
        }
        let fixture = try RoutedPreparationFixture(
            defOverride: layout, additionalMacro: supplyMaster, netlistOverride: source
        )
        let context = try fixture.context()
        let prepared: PreparedNativeRoutedPEXInput
        do {
            prepared = try DefaultNativeRoutedPEXInputPreparer().prepare(
                context: context, requiredCornerIDs: ["nominal"]
            )
        } catch {
            try fixture.remove()
            throw error
        }
        try fixture.remove()
        #expect(prepared.sourceJoin.instanceCount == 2)
        #expect(prepared.sourceJoin.nets.map(\.defNetName) == ["signal"])
        #expect(prepared.sourceJoin.nets.first?.terminalNames == ["input", "U2:A"])
        #expect(prepared.sourceJoin.defArtifactID == fixture.def.id)
        #expect(prepared.sourceJoin.sourceNetlistArtifactID == fixture.netlist.id)
    }
}
