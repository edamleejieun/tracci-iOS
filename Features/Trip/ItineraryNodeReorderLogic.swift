import SwiftUI

enum ItineraryNodeReorderLogic {
    enum AutoScrollDirection: Equatable {
        case up, down, none
    }

    static func targetNodeID(
        draggedCenterY: CGFloat,
        orderedIDs: [String],
        frames: [String: CGRect]
    ) -> String? {
        orderedIDs.min { lhs, rhs in
            let left = abs((frames[lhs]?.midY ?? .greatestFiniteMagnitude) - draggedCenterY)
            let right = abs((frames[rhs]?.midY ?? .greatestFiniteMagnitude) - draggedCenterY)
            return left < right
        }
    }

    static func autoScrollDirection(
        fingerY: CGFloat,
        visibleMinY: CGFloat,
        visibleMaxY: CGFloat,
        edgeInset: CGFloat
    ) -> AutoScrollDirection {
        if fingerY <= visibleMinY + edgeInset { return .up }
        if fingerY >= visibleMaxY - edgeInset { return .down }
        return .none
    }
}

struct ItineraryNodeReorderFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(
        value: inout [String: CGRect],
        nextValue: () -> [String: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, newValue in newValue })
    }
}
