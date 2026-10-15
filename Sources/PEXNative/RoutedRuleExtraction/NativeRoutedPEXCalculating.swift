import PEXCore

public protocol NativeRoutedPEXCalculating: Sendable {
    func calculate(input: NativeRoutedPEXInput, model: PEXOpenRCXSourceModel, cornerID: PEXCornerID,
                   limits: NativeRoutedPEXLimits, isCancelled: () -> Bool)
        throws(NativeRoutedPEXError) -> NativeRoutedPEXResult
}
