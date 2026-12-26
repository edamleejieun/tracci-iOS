import Foundation

/// Trip detail edge-pop decisions.
///
/// `shouldTakeOverEdgeGesture` is a routing query: the interactive-pop reporter
/// calls it on every layout pass. Keep it free of navigation side effects.
/// Map dismiss, reorder intercept, and the actual pop belong in `outcomeForPopBegan`.
enum TripDetailInteractivePopPolicy {
    enum PopBeganOutcome: Equatable {
        case dismissMap
        case confirmAbandonReorder
        case exitReorderAndPop
        case pop
        case ignore
    }

    static func shouldTakeOverEdgeGesture(
        isMapExploreChromeVisible: Bool,
        isNodeReorderMode: Bool,
        isRootDetailPage: Bool
    ) -> Bool {
        isMapExploreChromeVisible || isNodeReorderMode || isRootDetailPage
    }

    static func outcomeForPopBegan(
        isMapExploreChromeVisible: Bool,
        isNodeReorderMode: Bool,
        isReorderDirty: Bool,
        isRootDetailPage: Bool
    ) -> PopBeganOutcome {
        if isMapExploreChromeVisible {
            return .dismissMap
        }
        if isNodeReorderMode {
            return isReorderDirty ? .confirmAbandonReorder : .exitReorderAndPop
        }
        return isRootDetailPage ? .pop : .ignore
    }
}
