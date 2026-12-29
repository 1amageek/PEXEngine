import Foundation

/// Finds fields that carry a proposal instead of a fact in encoded PEX output.
public enum PEXProposalScanner {
    private static let proposalFragments = [
        "suggest", "hint", "repair", "priority", "recommend", "nextaction", "objective", "candidateaction",
    ]

    /// Returns the path of every proposal field in the JSON document.
    ///
    /// - Parameters:
    ///   - data: The encoded JSON document.
    ///   - allowsEmptyCorrections: Accepts an empty `suggestedActions` array, which tool
    ///     readiness and extractor diagnostics encode when no caller input is missing.
    /// - Throws: An error when the data is not valid JSON.
    public static func proposalPaths(
        in data: Data,
        allowsEmptyCorrections: Bool = false
    ) throws -> [String] {
        let document = try JSONSerialization.jsonObject(with: data)
        var paths: [String] = []
        collect(document, path: "$", allowsEmptyCorrections: allowsEmptyCorrections, into: &paths)
        return paths.sorted()
    }

    private static func collect(
        _ value: Any,
        path: String,
        allowsEmptyCorrections: Bool,
        into paths: inout [String]
    ) {
        if let object = value as? [String: Any] {
            for (key, child) in object {
                let childPath = "\(path).\(key)"
                let normalizedKey = key.lowercased().filter(\.isLetter)
                let isEmptyCorrection = key == "suggestedActions" && (child as? [Any])?.isEmpty == true
                if proposalFragments.contains(where: normalizedKey.contains),
                   !(allowsEmptyCorrections && isEmptyCorrection) {
                    paths.append(childPath)
                }
                collect(child, path: childPath, allowsEmptyCorrections: allowsEmptyCorrections, into: &paths)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() {
                collect(
                    child,
                    path: "\(path)[\(index)]",
                    allowsEmptyCorrections: allowsEmptyCorrections,
                    into: &paths
                )
            }
        }
    }
}
