import PEXCore

public protocol NativeRoutedPEXInputPreparing: Sendable {
    func prepare(context: PEXExecutionContext, requiredCornerIDs: [PEXCornerID], isCancelled: () -> Bool)
        throws(NativeRoutedPEXPreparationError) -> PreparedNativeRoutedPEXInput
}
