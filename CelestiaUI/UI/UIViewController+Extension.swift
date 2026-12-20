// UIViewController+Extension.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import LinkPresentation
import UIKit

private let navigationWillShowNotification = Notification.Name("UINavigationControllerWillShowViewControllerNotification")

public enum PopoverSource {
    case barButtonItem(barButtonItem: UIBarButtonItem)
    case view(view: UIView, sourceRect: CGRect?)
}

public extension UIViewController {
    func install(_ child: UIViewController, safeAreaEdges: NSDirectionalRectEdge = []) {
        addChild(child)

        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)

        if safeAreaEdges.contains(.leading) {
            child.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor).isActive = true
        } else {
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        }

        if safeAreaEdges.contains(.trailing) {
            child.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor).isActive = true
        } else {
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor).isActive = true
        }

        if safeAreaEdges.contains(.top) {
            child.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor).isActive = true
        } else {
            child.view.topAnchor.constraint(equalTo: view.topAnchor).isActive = true
        }

        if safeAreaEdges.contains(.bottom) {
            child.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor).isActive = true
        } else {
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor).isActive = true
        }

        child.didMove(toParent: self)
    }

    func remove() {
        guard parent != nil else { return }

        willMove(toParent: nil)
        view.removeFromSuperview()
        removeFromParent()
    }

    func stopObservingWindowTitle() {
        _titleObservation?.invalidate()
        _titleObservation = nil
        _subtitleObservation?.invalidate()
        _subtitleObservation = nil
    }

    func observeWindowTitle(for viewController: UIViewController) {
        stopObservingWindowTitle()
        _titleObservation = viewController.observe(\.windowTitle, options: [.initial, .new]) { [weak self] (viewController, _) in
            Task { @MainActor in
                guard let self = self else { return }
                self.windowTitle = viewController.windowTitle
            }
        }
        _subtitleObservation = viewController.observe(\.windowSubtitle, options: [.initial, .new]) { [weak self] (viewController, _) in
            Task { @MainActor in
                guard let self else { return }
                self.windowSubtitle = viewController.windowSubtitle
            }
        }
    }
}

public extension UIViewController {
    @objc var minimumSheetHeight: CGFloat {
        let safeAreaInsets = view.safeAreaInsets
        return safeAreaInsets.top + safeAreaInsets.bottom
    }
}

public extension UITabBarController {
    override var minimumSheetHeight: CGFloat {
        return selectedViewController?.minimumSheetHeight ?? super.minimumSheetHeight
    }
}

public extension UINavigationController {
    override var minimumSheetHeight: CGFloat {
        return topViewController?.minimumSheetHeight ?? super.minimumSheetHeight
    }
}

public extension UISplitViewController {
    override var minimumSheetHeight: CGFloat {
        return viewControllers.map({ $0.minimumSheetHeight }).max() ?? super.minimumSheetHeight
    }
}

private struct UIViewControllerAssociatedKeys {
    @MainActor
    static var _titleObservation: UInt8 = 0
    @MainActor
    static var _subtitleObservation: UInt8 = 0
    @MainActor
    static var windowTitle: UInt8 = 0
    @MainActor
    static var windowSubtitle: UInt8 = 0
}

fileprivate extension UIViewController {
    var _subtitleObservation: NSKeyValueObservation? {
        get { return objc_getAssociatedObject(self, &UIViewControllerAssociatedKeys._subtitleObservation) as? NSKeyValueObservation }
        set { objc_setAssociatedObject(self, &UIViewControllerAssociatedKeys._subtitleObservation, newValue, objc_AssociationPolicy.OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    var _titleObservation: NSKeyValueObservation? {
        get { return objc_getAssociatedObject(self, &UIViewControllerAssociatedKeys._titleObservation) as? NSKeyValueObservation }
        set { objc_setAssociatedObject(self, &UIViewControllerAssociatedKeys._titleObservation, newValue, objc_AssociationPolicy.OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

public extension UIViewController {
    @objc dynamic var windowSubtitle: String? {
        get { return objc_getAssociatedObject(self, &UIViewControllerAssociatedKeys.windowSubtitle) as? String }
        set { objc_setAssociatedObject(self, &UIViewControllerAssociatedKeys.windowSubtitle, newValue, objc_AssociationPolicy.OBJC_ASSOCIATION_COPY_NONATOMIC) }
    }

    @objc dynamic var windowTitle: String? {
        get { return objc_getAssociatedObject(self, &UIViewControllerAssociatedKeys.windowTitle) as? String }
        set { objc_setAssociatedObject(self, &UIViewControllerAssociatedKeys.windowTitle, newValue, objc_AssociationPolicy.OBJC_ASSOCIATION_COPY_NONATOMIC) }
    }
}

public class BaseNavigationController: UINavigationController {
    public override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)

        commonInit()
    }

    public override init(rootViewController: UIViewController) {
        super.init(rootViewController: rootViewController)

        commonInit()
    }

    public override init(navigationBarClass: AnyClass?, toolbarClass: AnyClass?) {
        super.init(navigationBarClass: navigationBarClass, toolbarClass: toolbarClass)

        commonInit()
    }

    public required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)

        commonInit()
    }

    private func commonInit() {
        NotificationCenter.default.addObserver(self, selector: #selector(willShowViewController(_:)), name: navigationWillShowNotification, object: self)
    }

    @objc private func willShowViewController(_ notification: Notification) {
        guard let viewController = notification.userInfo?["UINavigationControllerNextVisibleViewController"] as? UIViewController else { return }

        observeWindowTitle(for: viewController)
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
public protocol NativeSheetPresentationContainer: UIViewController {
    var nativeSheetContentController: UIViewController { get }
}

protocol NativeSheetCloseButtonHandling: UIViewController {
    func installNativeSheetCloseButton(_ item: UIBarButtonItem, dismissHandler: @escaping () -> Void)
}

private enum NativeSheetKeys {
    @MainActor static var presentation: UInt8 = 0
    @MainActor static var navigationControls: UInt8 = 0
    @MainActor static var navigationItemState: UInt8 = 0
}

public extension UIViewController {
    func prepareForNativeSheetPresentation(title: String? = nil) -> UIViewController {
        let presented: UIViewController
        if self is UINavigationController || self is UITabBarController || self is NativeSheetPresentationContainer {
            presented = self
        } else {
            presented = BaseNavigationController(rootViewController: self)
            presented.modalPresentationStyle = modalPresentationStyle
            presented.isModalInPresentation = isModalInPresentation
        }
        let presentation = NativeSheetPresentation(root: presented, fallbackTitle: title)
        objc_setAssociatedObject(presented, &NativeSheetKeys.presentation, presentation, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        presentation.configure(presented)
        return presented
    }

    func updateNativeSheetNavigationIfNeeded() {
        var container: UIViewController? = self
        while let current = container {
            if let presentation = objc_getAssociatedObject(current, &NativeSheetKeys.presentation) as? NativeSheetPresentation {
                presentation.configure(self)
                return
            }
            container = current.parent
        }
    }
}

@MainActor private final class NativeSheetPresentation: NSObject {
    weak var root: UIViewController?
    let fallbackTitle: String?

    init(root: UIViewController, fallbackTitle: String?) {
        self.root = root
        self.fallbackTitle = fallbackTitle
        super.init()
    }

    func configure(_ controller: UIViewController) {
        if let navigation = controller as? UINavigationController {
            if let controls = objc_getAssociatedObject(navigation, &NativeSheetKeys.navigationControls) as? NativeSheetNavigationControls {
                controls.updateTopViewController()
            } else {
                let controls = NativeSheetNavigationControls(navigation: navigation, presentation: self)
                objc_setAssociatedObject(navigation, &NativeSheetKeys.navigationControls, controls, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
        } else if let tabs = controller as? UITabBarController {
            let controllers = tabs.viewControllers ?? []
            if controllers.contains(where: { !($0 is UINavigationController || $0 is NativeSheetPresentationContainer) }) {
                let selectedIndex = tabs.selectedIndex
                tabs.setViewControllers(nil, animated: false)
                let wrapped = controllers.map { child -> UIViewController in
                    if child is UINavigationController || child is NativeSheetPresentationContainer {
                        return child
                    }
                    let navigation = BaseNavigationController(rootViewController: child)
                    navigation.tabBarItem = child.tabBarItem
                    return navigation
                }
                tabs.setViewControllers(wrapped, animated: false)
                tabs.selectedIndex = min(selectedIndex, max(0, wrapped.count - 1))
            }
            for child in tabs.viewControllers ?? [] {
                configure(child)
            }
        } else if let container = controller as? NativeSheetPresentationContainer {
            configure(container.nativeSheetContentController)
        }
    }

    @objc func closeSheet() {
        root?.presentingViewController?.dismiss(animated: true)
    }
}

private final class NativeSheetCloseButtonItem: UIBarButtonItem {}

@MainActor private final class NativeSheetNavigationItemState {
    let closeButton: UIBarButtonItem
    var automaticTitle: String?

    init(presentation: NativeSheetPresentation) {
        closeButton = NativeSheetCloseButtonItem(barButtonSystemItem: .close, target: presentation, action: #selector(NativeSheetPresentation.closeSheet))
    }
}

@MainActor private final class NativeSheetNavigationControls: NSObject {
    private weak var navigation: UINavigationController?
    private weak var shownController: UIViewController?
    private let presentation: NativeSheetPresentation
    private var observations: [NSKeyValueObservation] = []
    private var itemState: NativeSheetNavigationItemState?
    private var isUpdating = false

    init(navigation: UINavigationController, presentation: NativeSheetPresentation) {
        self.navigation = navigation
        self.presentation = presentation
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(willShowViewController(_:)), name: navigationWillShowNotification, object: navigation)
        updateTopViewController()
    }

    func updateTopViewController() {
        guard let navigation, let top = navigation.topViewController else { return }
        navigation.setNavigationBarHidden(false, animated: false)
        observe(top)
    }

    @objc private func willShowViewController(_ notification: Notification) {
        guard let next = notification.userInfo?["UINavigationControllerNextVisibleViewController"] as? UIViewController else { return }
        navigation?.setNavigationBarHidden(false, animated: false)
        observe(next)
        navigation?.transitionCoordinator?.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self, let top = self.navigation?.topViewController else { return }
            self.observe(top)
        }
    }

    private func observe(_ controller: UIViewController) {
        controller.loadViewIfNeeded()
        if shownController !== controller {
            observations = []
            shownController = controller
            if let state = objc_getAssociatedObject(controller, &NativeSheetKeys.navigationItemState) as? NativeSheetNavigationItemState {
                itemState = state
            } else {
                let state = NativeSheetNavigationItemState(presentation: presentation)
                objc_setAssociatedObject(controller, &NativeSheetKeys.navigationItemState, state, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                itemState = state
            }
            observations = [
                controller.navigationItem.observe(\.rightBarButtonItems, options: .new) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.updateNavigationItem() }
                },
                controller.navigationItem.observe(\.rightBarButtonItem, options: .new) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.updateNavigationItem() }
                },
                controller.navigationItem.observe(\.title, options: .new) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.updateNavigationItem() }
                },
            ]
        }
        updateNavigationItem()
    }

    private func updateNavigationItem() {
        guard !isUpdating, let controller = shownController, let itemState else { return }
        isUpdating = true
        defer { isUpdating = false }
        let closeButton = itemState.closeButton
        if let custom = controller as? NativeSheetCloseButtonHandling {
            custom.installNativeSheetCloseButton(closeButton) { [weak presentation = presentation] in
                presentation?.closeSheet()
            }
        } else {
            let existingItems = controller.navigationItem.rightBarButtonItems ?? []
            // UIKit lays out trailing items from the screen edge inward.
            let items = [closeButton] + existingItems.filter { !($0 is NativeSheetCloseButtonItem) }
            if !existingItems.elementsEqual(items, by: { $0 === $1 }) {
                controller.navigationItem.rightBarButtonItems = items
            }
        }
        if let fallbackTitle = presentation.fallbackTitle {
            let title = controller.navigationItem.title
            if title?.isEmpty != false || title == itemState.automaticTitle {
                if fallbackTitle != title {
                    itemState.automaticTitle = fallbackTitle
                    controller.navigationItem.title = fallbackTitle
                }
            }
        }
    }
}
#endif

public extension UIViewController {
    var front: UIViewController? {
        guard isViewLoaded else { return nil }
        if let presented = presentedViewController { return presented.front }
        return self
    }
}

public extension UIViewController {
    @discardableResult func showError(_ title: String, detail: String? = nil, source: PopoverSource? = nil) -> UIAlertController {
        let alert = UIAlertController(title: title, message: detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: CelestiaString("OK", comment: ""), style: .default, handler: nil))
        presentAlert(alert, source: source)
        return alert
    }

    @discardableResult func showOption(_ title: String, message: String? = nil, confirmButtonTitle: String? = nil, source: PopoverSource? = nil, completion: ((Bool) -> Void)? = nil) -> UIAlertController {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        let confirmAction = UIAlertAction(title: confirmButtonTitle ?? CelestiaString("OK", comment: ""), style: .default, handler: { (_) in
            completion?(true)
        })
        alert.addAction(confirmAction)
        alert.addAction(UIAlertAction(title: CelestiaString("Cancel", comment: ""), style: .cancel, handler: { (_) in
            completion?(false)
        }))
        alert.preferredAction = confirmAction
        presentAlert(alert, source: source)
        return alert
    }

    @discardableResult func showLoading(_ title: String, source: PopoverSource? = nil, cancelHandelr: (() -> Void)? = nil) -> UIAlertController {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        if let cancel = cancelHandelr {
            alert.addAction(UIAlertAction(title: CelestiaString("Cancel", comment: ""), style: .cancel) { _ in
                cancel()
            })
        }
        presentAlert(alert, source: source)
        return alert
    }

    private func commonSelectionActionSheet(_ title: String?, options: [String], permittedArrowDirections: UIPopoverArrowDirection = .any, completion: ((Int?) -> Void)?) -> UIAlertController {
        #if targetEnvironment(macCatalyst)
        let alertStyle: UIAlertController.Style
        if options.count > 3 {
            alertStyle = .actionSheet
        } else {
            alertStyle = .alert
        }
        #else
        let alertStyle = UIAlertController.Style.actionSheet
        #endif
        let alert = UIAlertController(title: title, message: nil, preferredStyle: alertStyle)
        for (index, option) in options.enumerated() {
            alert.addAction(UIAlertAction(title: option, style: .default) { _ in
                completion?(index)
            })
        }
        alert.addAction(UIAlertAction(title: CelestiaString("Cancel", comment: ""), style: .cancel, handler: { _ in
            completion?(nil)
        }))
        alert.popoverPresentationController?.permittedArrowDirections = permittedArrowDirections
        return alert
    }

    @discardableResult func showSelection(_ title: String?, options: [String], source: PopoverSource?, completion: ((Int?) -> Void)?) -> UIAlertController {
        let alert = commonSelectionActionSheet(title, options: options, completion: completion)
        presentAlert(alert, source: source)
        return alert
    }

    func presentAlert(_ alert: UIAlertController, source: PopoverSource?, completion: (() -> Void)? = nil) {
        present(alert, source: source, completion: completion)
    }

    func presentWithStatusBarWorkaround(_ viewController: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.3, *), traitCollection.userInterfaceIdiom == .pad {
            // Observed on iPadOS 27.3 beta 1: presenting with a hidden status bar in a
            // full-screen window can trigger UIKit's observation/layout feedback loop.
            // Let the presentation own status-bar appearance; UIKit restores the
            // presenter's policy on dismissal.
            viewController.modalPresentationCapturesStatusBarAppearance = true
        }
        #endif
        present(viewController, animated: animated, completion: completion)
    }

    func present(_ viewController: UIViewController, source: PopoverSource?, completion: (() -> Void)? = nil) {
        // Present from the top view controller to ensure that it can get presented correctly
        var presentingController = self
        while let viewController = presentingController.presentedViewController, !viewController.isBeingDismissed {
            presentingController = viewController
        }
        switch source {
        case .barButtonItem(let barButtonItem):
            viewController.popoverPresentationController?.barButtonItem = barButtonItem
            viewController.popoverPresentationController?.permittedArrowDirections = .any
        case .view(let view, let sourceRect):
            viewController.popoverPresentationController?.sourceView = view
            viewController.popoverPresentationController?.sourceRect = sourceRect ?? view.bounds
            viewController.popoverPresentationController?.permittedArrowDirections = .any
        case .none:
            let sourceRectRequired: Bool
            if let alert = viewController as? UIAlertController, alert.preferredStyle == .actionSheet {
                sourceRectRequired = true
            } else if viewController is UIActivityViewController {
                sourceRectRequired = true
            } else {
                sourceRectRequired = false
            }
            if sourceRectRequired {
                viewController.popoverPresentationController?.sourceView = view
                viewController.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
                viewController.popoverPresentationController?.permittedArrowDirections = []
            }
        }
        presentingController.presentWithStatusBarWorkaround(viewController, animated: true, completion: completion)
    }

    func getTextInput(_ title: String, message: String? = nil, text: String? = nil, placeholder: String? = nil, keyboardType: UIKeyboardType = .default, source: PopoverSource? = nil) async -> String? {
        return await withCheckedContinuation { continuation in
            showTextInput(title, message: message, text: text, placeholder: placeholder, keyboardType: keyboardType, source: source) { result in
                continuation.resume(returning: result)
            }
        }
    }

    @discardableResult func showTextInput(_ title: String, message: String? = nil, text: String? = nil, placeholder: String? = nil, keyboardType: UIKeyboardType = .default, source: PopoverSource? = nil, completion: ((String?) -> Void)? = nil) -> UIAlertController {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        let confirmAction = UIAlertAction(title: CelestiaString("OK", comment: ""), style: .default, handler: { [unowned alert] (_) in
            completion?(alert.textFields?.first?.text ?? "")
        })
        alert.addTextField { (textField) in
            textField.text = text
            textField.placeholder = placeholder
            textField.keyboardAppearance = .dark
            textField.keyboardType = keyboardType
        }
        alert.addAction(confirmAction)
        alert.addAction(UIAlertAction(title: CelestiaString("Cancel", comment: ""), style: .cancel, handler: { (_) in
            completion?(nil)
        }))
        alert.preferredAction = confirmAction
        presentAlert(alert, source: source)
        return alert
    }

    func getDateInput(_ title: String, format: String, source: PopoverSource? = nil) async -> Date? {
        return await withCheckedContinuation { continuation in
            showDateInput(title, format: format, source: source) { result in
                continuation.resume(returning: result)
            }
        }
    }

    func showDateInput(_ title: String, format: String, source: PopoverSource? = nil, completion: ((Date?) -> Void)? = nil) {
        let formatter = DateFormatter()
        formatter.dateFormat = format
        showTextInput(title, message: nil, text: nil, placeholder: formatter.string(from: Date()), source: source) { result in
            guard let result = result else {
                // cancelled, do not call completion
                return
            }
            completion?(formatter.date(from: result))
        }
    }

    func showShareSheet(for item: Any, source: PopoverSource? = nil) {
        let activityController = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        callAfterDismissCurrent(animated: true) { [weak self] in
            guard let self = self else { return }
            self.present(activityController, source: source)
        }
    }

    func callAfterDismissCurrent(animated: Bool, block: @escaping () -> Void) {
        if presentedViewController == nil || presentedViewController?.isBeingDismissed == true {
            block()
        } else {
            dismiss(animated: animated) {
                block()
            }
        }
    }

    func shareURL(_ url: String, placeholder: String) {
        let showShareFail: (String?) -> Void = { [unowned self] message in
            self.showError(CelestiaString("Cannot share URL", comment: "Failed to share a URL"), detail: message)
        }
        guard let url = URL(string: url) else {
            showShareFail(nil)
            return
        }

        class CelestiaURLObject: NSObject, UIActivityItemSource {
            func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
                return url
            }

            func activityViewController(_ activityViewController: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
                if activityType == .copyToPasteboard {
                    return url.absoluteString
                }
                return url
            }

            func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
                let metadata = LPLinkMetadata()
                metadata.url = url
                metadata.title = title
                metadata.originalURL = url
                return metadata
            }

            let title: String
            let url: URL

            init(title: String, url: URL) {
                self.title = title
                self.url = url
                super.init()
            }
        }

        showShareSheet(for: CelestiaURLObject(title: placeholder, url: url))
    }
}
