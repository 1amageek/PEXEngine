import CircuiteFoundation
import PEXCore
import PEXNative

/// Exact source preparation, not a numerical extraction or process qualification result.
public struct PreparedNativeRoutedPEXInput: Sendable {
    public let input: NativeRoutedPEXInput
    public let model: PEXOpenRCXSourceModel
    public let limits: NativeRoutedPEXLimits
    public let sourceJoin: NativeRoutedPEXSourceJoinEvidence
    public let sourceReferences: [ArtifactReference]

    init(input: NativeRoutedPEXInput, model: PEXOpenRCXSourceModel, limits: NativeRoutedPEXLimits,
         sourceReferences: [ArtifactReference], sourceJoin: NativeRoutedPEXSourceJoinEvidence) {
        self.input = input; self.model = model; self.limits = limits
        self.sourceReferences = sourceReferences; self.sourceJoin = sourceJoin
    }
}
