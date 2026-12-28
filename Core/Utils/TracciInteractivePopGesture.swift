import SwiftUI
import UIKit

extension View {
    func tracciInteractivePopGesture(
        shouldHandlePop: @escaping () -> Bool,
        onPopBegan: (() -> Bool)? = nil,
        onPopFinished: @escaping () -> Void
    ) -> some View {
        overlay(
            TracciInteractivePopGestureReporter(
                shouldHandlePop: shouldHandlePop,
                onPopBegan: onPopBegan,
                onPopFinished: onPopFinished
            )
            // 这层不参与命中测试：手势识别器挂在导航控制器的视图上，浮层一旦吃下触摸
            // 就会把左边缘整条内容的触摸吞掉（含左上返回键与从左侧起手的滚动）。
            .allowsHitTesting(false)
        )
    }
}

private struct TracciInteractivePopGestureReporter: UIViewControllerRepresentable {
    let shouldHandlePop: () -> Bool
    let onPopBegan: (() -> Bool)?
    let onPopFinished: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            shouldHandlePop: shouldHandlePop,
            onPopBegan: onPopBegan,
            onPopFinished: onPopFinished
        )
    }

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.onResolveNavigationController = { navigationController in
            context.coordinator.attach(to: navigationController)
        }
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        context.coordinator.shouldHandlePop = shouldHandlePop
        context.coordinator.onPopBegan = onPopBegan
        context.coordinator.onPopFinished = onPopFinished

        DispatchQueue.main.async {
            controller.resolveNavigationController()
        }
        // 路径深度变化会走到这里（闭包每次渲染都重建）：按方案 A 重排接管权。
        context.coordinator.syncGestureRouting()
    }

    final class Controller: UIViewController {
        var onResolveNavigationController: ((UINavigationController) -> Void)?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            resolveNavigationController()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            resolveNavigationController()
        }

        func resolveNavigationController() {
            guard let navigationController = resolvedNavigationController() else { return }
            onResolveNavigationController?(navigationController)
        }

        private func resolvedNavigationController() -> UINavigationController? {
            if let navigationController { return navigationController }
            var current: UIViewController? = self
            while let viewController = current {
                if let navigationController = viewController as? UINavigationController {
                    return navigationController
                }
                if let navigationController = viewController.navigationController {
                    return navigationController
                }
                current = viewController.parent
            }
            return nil
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === edgePanGestureRecognizer,
                  let view = gestureRecognizer.view
            else { return true }
            return gestureRecognizer.location(in: view).x <= 32
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // 地图 MKMapView 和列表滚动会抢走 pan；不允许同时识别时，左缘返回在地图页起不来。
            true
        }

        var shouldHandlePop: () -> Bool
        var onPopBegan: (() -> Bool)?
        var onPopFinished: () -> Void
        private weak var navigationController: UINavigationController?
        private weak var gestureHostView: UIView?
        private weak var edgePanGestureRecognizer: UIPanGestureRecognizer?
        private var isHandlingPop = false
        private var didReportPop = false
        private var disabledNavigationControllerID: ObjectIdentifier?

        private static var disabledNavigationControllerCounts: [ObjectIdentifier: Int] = [:]
        private static let zoomDismissRecognizerPrefix = "com.apple.UIKit.ZoomInteractiveDismiss"

        init(
            shouldHandlePop: @escaping () -> Bool,
            onPopBegan: (() -> Bool)?,
            onPopFinished: @escaping () -> Void
        ) {
            self.shouldHandlePop = shouldHandlePop
            self.onPopBegan = onPopBegan
            self.onPopFinished = onPopFinished
        }

        deinit {
            restoreNativeInteractivePopIfNeeded()
            detachEdgePanGesture()
        }

        func attach(to navigationController: UINavigationController) {
            if self.navigationController !== navigationController {
                restoreNativeInteractivePopIfNeeded()
                detachEdgePanGesture()
            }

            self.navigationController = navigationController
            installEdgePanGestureIfNeeded(on: navigationController.view)
            // 方案 A（2026-09-15 拍板）：接管权跟随 shouldHandlePop 走，不再无条件禁原生手势。
            syncGestureRouting()
        }

        /// 挂在导航控制器的视图上——识别器在祖先视图上依然能收到下发给内容的触摸，
        /// 系统的 `interactivePop` 自己也是这么挂的；挂在页面浮层上则会吃掉浮层下的触摸。
        private func installEdgePanGestureIfNeeded(on view: UIView) {
            guard edgePanGestureRecognizer == nil else { return }

            // iOS 27 上系统 edge/content/zoom 关掉后，UIScreenEdgePan 经常根本收不到触摸；
            // 改用普通 pan，并在 shouldBegin 里限制左缘 32pt，才能接管返回。
            let recognizer = UIPanGestureRecognizer(
                target: self,
                action: #selector(handleInteractivePopGesture(_:))
            )
            recognizer.name = "tracci.interactivePop"
            recognizer.delegate = self
            recognizer.cancelsTouchesInView = false
            view.addGestureRecognizer(recognizer)

            gestureHostView = view
            edgePanGestureRecognizer = recognizer
        }

        /// 识别器的 target 是自己，绝不能留在导航视图上比本对象活得久。
        private func detachEdgePanGesture() {
            guard let recognizer = edgePanGestureRecognizer else { return }
            gestureHostView?.removeGestureRecognizer(recognizer)
            edgePanGestureRecognizer = nil
            gestureHostView = nil
        }

        /// 「仅根页接管」：根页用自己的边缘手势（禁原生，防两套手势打架）；
        /// 非根页停掉自己的手势、归还原生 pop——二级页保住系统跟手转场。
        /// 历史上这里无条件禁用整个 NavigationStack 的原生手势且不分层级，
        /// 曾让「我的」二级页失去系统侧滑返回。
        func syncGestureRouting() {
            let isRoot = shouldHandlePop()
            edgePanGestureRecognizer?.isEnabled = isRoot
            if isRoot {
                navigationController.map { disableNativeInteractivePopIfNeeded($0) }
            } else {
                restoreNativeInteractivePopIfNeeded()
            }
        }

        private func disableNativeInteractivePopIfNeeded(_ navigationController: UINavigationController) {
            let id = ObjectIdentifier(navigationController)
            if disabledNavigationControllerID != id {
                Self.disabledNavigationControllerCounts[id, default: 0] += 1
                disabledNavigationControllerID = id
            }
            // SwiftUI 可能在后续 layout 里重新打开系统手势，所以每次接管都再关一次。
            setNativePopGesturesEnabled(false, on: navigationController)
        }

        private func restoreNativeInteractivePopIfNeeded() {
            guard let id = disabledNavigationControllerID else { return }
            let remainingCount = max((Self.disabledNavigationControllerCounts[id] ?? 1) - 1, 0)

            if remainingCount == 0 {
                Self.disabledNavigationControllerCounts[id] = nil
                if let navigationController {
                    setNativePopGesturesEnabled(true, on: navigationController)
                }
            } else {
                Self.disabledNavigationControllerCounts[id] = remainingCount
            }

            disabledNavigationControllerID = nil
        }

        /// 系统返回不止 `interactivePop`：iOS 26 还有 content swipe。
        /// 首页卡片 zoom 推进详情后，还会挂上 `ZoomInteractiveDismiss*`。
        /// 其中 `SwipeDown` 在 iOS 27 上也会吃左缘横滑；只关 edge/content/LeadingEdgePan
        /// 时，地图和脏排序拦截仍会被直接 pop 掉。
        private func setNativePopGesturesEnabled(
            _ enabled: Bool,
            on navigationController: UINavigationController
        ) {
            navigationController.interactivePopGestureRecognizer?.isEnabled = enabled
            if #available(iOS 26.0, *) {
                navigationController.interactiveContentPopGestureRecognizer?.isEnabled = enabled
            }
            setNamedPopRecognizersEnabled(enabled, in: navigationController.view)
            var ancestor: UIView? = navigationController.view.superview
            while let view = ancestor {
                setNamedPopRecognizersEnabled(enabled, in: view)
                ancestor = view.superview
            }
            if let window = navigationController.view.window {
                setNamedPopRecognizersEnabled(enabled, in: window)
            }
        }

        private func setNamedPopRecognizersEnabled(_ enabled: Bool, in view: UIView) {
            for recognizer in view.gestureRecognizers ?? [] {
                let name = recognizer.name
                if name == "UINavigationController.edgeSwipe"
                    || name == "UINavigationController.contentSwipe"
                    || (name ?? "").hasPrefix(Self.zoomDismissRecognizerPrefix) {
                    recognizer.isEnabled = enabled
                }
            }
            for subview in view.subviews {
                setNamedPopRecognizersEnabled(enabled, in: subview)
            }
        }

        @objc private func handleInteractivePopGesture(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began:
                // Routing queries run on every layout pass. Side effects such as
                // leaving reorder mode belong only to a real edge-pop begin.
                isHandlingPop = onPopBegan?() ?? shouldHandlePop()
                didReportPop = false
            case .ended:
                finishIfThresholdPassed(recognizer)
            case .cancelled, .failed:
                isHandlingPop = false
                didReportPop = false
            default:
                break
            }
        }

        private func finishIfThresholdPassed(_ recognizer: UIPanGestureRecognizer) {
            guard isHandlingPop else { return }

            let translation = recognizer.translation(in: recognizer.view)
            let velocity = recognizer.velocity(in: recognizer.view)
            let passedDistance = translation.x > 72 && abs(translation.x) > abs(translation.y) * 1.35
            let passedVelocity = velocity.x > 520 && abs(velocity.x) > abs(velocity.y) * 1.2

            guard passedDistance || passedVelocity else {
                isHandlingPop = false
                didReportPop = false
                return
            }

            reportPopFinished()
        }

        private func reportPopFinished() {
            guard !didReportPop else { return }
            didReportPop = true
            isHandlingPop = false
            onPopFinished()
            #if DEBUG
            print("[TabBarPath:InteractivePop] completed")
            #endif
        }
    }
}
