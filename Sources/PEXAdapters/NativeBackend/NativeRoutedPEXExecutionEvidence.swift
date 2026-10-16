import CircuiteFoundation
import PEXCore
import PEXNative

/// Exact source observations for one measured routed execution; not process qualification.
public struct NativeRoutedPEXExecutionEvidence: Sendable, Codable {
    public static let inputFileName = "native-routed-input.json"
    public static let resultFileName = "native-routed-result.json"
    public static let sourceFileName = "native-routed-source.json"
    public let version: Int
    public let configurationKind: PEXNativeConfigurationKind
    public let cornerID: PEXCornerID
    public let requestedCornerIDs: [PEXCornerID]
    public let sourceReferences: [ArtifactReference]
    public let sourceJoin: NativeRoutedPEXSourceJoinEvidence
    public let model: PEXOpenRCXSourceModel
    public let limits: NativeRoutedPEXLimits
    public let policy: NativePEXBackendPolicy
    public let image: NativePEXCodeImage
    public let executionIdentity: PEXBackendExecutionIdentity

    init(prepared: PreparedNativeRoutedPEXInput, context: PEXExecutionContext,
         policy: NativePEXBackendPolicy, image: NativePEXCodeImage, identity: PEXBackendExecutionIdentity) {
        version = 1; configurationKind = .routedOpenRCXV1; cornerID = context.corner.id
        requestedCornerIDs = context.requestedCornerIDs; sourceReferences = prepared.sourceReferences
        sourceJoin = prepared.sourceJoin; model = prepared.model; limits = prepared.limits; self.policy = policy
        self.image = image; executionIdentity = identity
    }
}
