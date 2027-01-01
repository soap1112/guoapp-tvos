import QuartzCore
import SwiftUI
import UIKit

/// CAMetalLayer 子类：忽略 MoltenVK 偶尔写入的 1x1 无效尺寸，避免闪烁。
final class MetalLayer: CAMetalLayer {
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set {
            guard newValue.width > 1, newValue.height > 1 else { return }
            super.drawableSize = newValue
        }
    }
}

/// 承载 Metal 渲染层的容器视图：自身的 layer 就是 MetalLayer。
final class PlayerHostContainerView: UIView {
    override class var layerClass: AnyClass { MetalLayer.self }

    var metalLayer: CAMetalLayer {
        guard let metal = layer as? CAMetalLayer else {
            preconditionFailure("Expected CAMetalLayer")
        }
        return metal
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
        metalLayer.backgroundColor = UIColor.black.cgColor
        metalLayer.framebufferOnly = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? 1.0
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }
}

/// mpv 的画面：建好容器视图后交给 PlayerController 绑定 Metal 层。
/// 全屏播放页与推荐页的 hero 共用（各自持有自己的 PlayerController）。
struct PlayerHostView: UIViewRepresentable {
    let controller: PlayerController

    init(controller: PlayerController) {
        self.controller = controller
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        controller.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// UIKit 级 Menu 键拦截：挂在播放页所在的容器视图控制器上，统一接管播放页返回键。
/// 不依赖 SwiftUI 焦点状态，也不与 `.onExitCommand` 竞争；在 `.ended` 后异步执行回调，
/// 确保 Menu 按键在 fullScreenCover 关闭前被完整消费，避免事件穿透到底层根控制器而退回 tvOS 桌面。
struct PlayerMenuCommandBridge: UIViewControllerRepresentable {
    let isEnabled: Bool
    let onMenu: () -> Void

    func makeUIViewController(context: Context) -> Controller {
        Controller(isEnabled: isEnabled, onMenu: onMenu)
    }

    func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.onMenu = onMenu
        uiViewController.setEnabled(isEnabled)
    }

    final class Controller: UIViewController {
        var onMenu: () -> Void
        private var isEnabled: Bool
        private weak var attachedView: UIView?
        private var menuRecognizer: UITapGestureRecognizer?

        init(isEnabled: Bool, onMenu: @escaping () -> Void) {
            self.isEnabled = isEnabled
            self.onMenu = onMenu
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func setEnabled(_ enabled: Bool) {
            isEnabled = enabled
            menuRecognizer?.isEnabled = enabled
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            detachRecognizer()
            attachRecognizerIfNeeded()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attachRecognizerIfNeeded()
        }

        private func attachRecognizerIfNeeded() {
            guard menuRecognizer == nil, let hostView = parent?.view else { return }
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleMenuPress))
            recognizer.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
            recognizer.isEnabled = isEnabled
            hostView.addGestureRecognizer(recognizer)
            attachedView = hostView
            menuRecognizer = recognizer
        }

        private func detachRecognizer() {
            if let recognizer = menuRecognizer, let hostView = attachedView {
                hostView.removeGestureRecognizer(recognizer)
            }
            menuRecognizer = nil
            attachedView = nil
        }

        @objc private func handleMenuPress() {
            guard isEnabled else { return }
            DispatchQueue.main.async { [weak self] in
                self?.onMenu()
            }
        }
    }
}
