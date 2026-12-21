import Foundation
import ShioriCore

/// Validates extension manifests and enforces semantic API version compatibility before JS evaluation.
public enum ExtensionAPIVersionValidator {
    public static func validate(
        manifest: ExtensionManifestDTO,
        hostAPIVersion: SemanticVersion
    ) throws {
        if manifest.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw RuntimeError.invalidManifest("Manifest 'id' must not be empty.")
        }
        if manifest.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw RuntimeError.invalidManifest("Manifest 'name' must not be empty.")
        }
        guard let required = SemanticVersion.parse(manifest.apiVersion) else {
            throw RuntimeError.invalidManifest("Invalid apiVersion: '\(manifest.apiVersion)'.")
        }
        guard required.isAPICompatible(withHost: hostAPIVersion) else {
            throw RuntimeError.incompatibleAPIVersion(
                required: manifest.apiVersion,
                supported: "\(hostAPIVersion.major).\(hostAPIVersion.minor)"
            )
        }
    }
}
