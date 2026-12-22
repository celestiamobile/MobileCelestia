// CelestiaDisplayController.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import AsyncGL
import CelestiaCore
import CelestiaFoundation
import CelestiaUI
import UIKit

protocol CelestiaDisplayControllerDelegate: AnyObject {
    func celestiaDisplayController(_ celestiaDisplayController: CelestiaDisplayController, loadingStatusUpdated status: String)
    func celestiaDisplayControllerLoadingFailedShouldRetry(_ celestiaDisplayController: CelestiaDisplayController) -> Bool
    func celestiaDisplayControllerLoadingFailed(_ celestiaDisplayController: CelestiaDisplayController)
    func celestiaDisplayControllerLoadingSucceeded(_ celestiaDisplayController: CelestiaDisplayController)
}

class CelestiaDisplayController: AsyncGLViewController {
    private let core: AppCore
    private let executor: CelestiaExecutor
    private let userDefaults: UserDefaults
    private let subscriptionManager: SubscriptionManager
    private let resourceManager: ResourceManager
    private let stateManager = StateManager.shared

    // MARK: rendering
    private nonisolated(unsafe) var currentSize: CGSize = .zero
    private nonisolated(unsafe) var lastFrameTimestamp: CFTimeInterval = 0

    private nonisolated(unsafe) var isLoaded = false
    private nonisolated let useSystemFonts: Bool
    private nonisolated let meshLod: Bool
    private nonisolated let useInteractionInertia: Bool
    private var isInBackground = false

    private var isReady: Bool {
        return isLoaded && !isInBackground
    }

    private nonisolated(unsafe) var dataDirectoryURL: UniformedURL!
    private nonisolated(unsafe) var configFileURL: UniformedURL!

    private var currentViewScale: CGFloat = 1
    private var verticalCornerAdaptedSafeAreaGuide: UILayoutGuide?
    private var horizontalCornerAdaptedSafeAreaGuide: UILayoutGuide?
    private var lastAppliedSafeAreaInsets: UIEdgeInsets?
    private var resizeSnapshot: UIView?
    private var resizeBlur: UIVisualEffectView?

    nonisolated(unsafe) weak var delegate: CelestiaDisplayControllerDelegate?

    #if targetEnvironment(macCatalyst)
    private static nonisolated let windowWillStartLiveResizeNotification = Notification.Name("NSWindowWillStartLiveResizeNotification")
    private static nonisolated let windowDidEndLiveResizeNotification = Notification.Name("NSWindowDidEndLiveResizeNotification")
    #endif

    private nonisolated(unsafe) var isRTL = false

    #if targetEnvironment(macCatalyst)
    private nonisolated(unsafe) var sensitivity: Double = 4.0
    #else
    private nonisolated(unsafe) var sensitivity: Double = 10.0
    #endif

    init(
        msaaEnabled: Bool,
        screen: UIScreen,
        initialFrameRate frameRate: Int,
        executor: CelestiaExecutor,
        subscriptionManager: SubscriptionManager,
        resourceManager: ResourceManager,
        core: AppCore,
        userDefaults: UserDefaults,
        featureFlags: FeatureFlags
    ) {
#if targetEnvironment(macCatalyst)
        let api = AsyncGLAPI.openGLCore41
#else
        let api = AsyncGLAPI.openGLES3
#endif
        self.subscriptionManager = subscriptionManager
        self.resourceManager = resourceManager
        self.core = core
        self.executor = executor
        self.userDefaults = userDefaults
        self.useSystemFonts = featureFlags.systemFonts
        self.meshLod = featureFlags.meshLod
        self.useInteractionInertia = featureFlags.interactionInertia
        super.init(msaaEnabled: msaaEnabled, initialFrameRate: frameRate, api: api, multiThreaded: false, executor: executor)

        if #available(iOS 17, *) {
            registerForTraitChanges([UITraitDisplayScale.self, UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
                self.displayScaleOrContentSizeCategoryChanged()
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        isRTL = UIView.userInterfaceLayoutDirection(for: view.semanticContentAttribute) == .rightToLeft

        #if targetEnvironment(macCatalyst)
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillStartLiveResizing(_:)), name: Self.windowWillStartLiveResizeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidEndLiveResizing(_:)), name: Self.windowDidEndLiveResizeNotification, object: nil)
        #else
        view.contentMode = .center
        #endif
        if #available(anyAppleOS 26.0, *) {
            verticalCornerAdaptedSafeAreaGuide = view.layoutGuide(
                for: .safeArea(cornerAdaptation: .vertical)
            )
            horizontalCornerAdaptedSafeAreaGuide = view.layoutGuide(
                for: .safeArea(cornerAdaptation: .horizontal)
            )
        }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()

        updateSafeAreaInsets()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        updateSafeAreaInsets()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)

        hideResizeSnapshot(resizeSnapshot, animated: false)
    }

    private func showResizeSnapshot() -> UIView? {
        hideResizeSnapshot(resizeSnapshot, animated: false)

        guard isViewLoaded, view.window != nil, isReady, !view.bounds.isEmpty else { return nil }
        guard let snapshot = view.resizableSnapshotView(from: view.bounds, afterScreenUpdates: false, withCapInsets: .zero) else {
            print("Failed to capture rendering view for resize transition.")
            return nil
        }

        func installOverlay(_ overlay: UIView) {
            overlay.isUserInteractionEnabled = false
            overlay.accessibilityElementsHidden = true
            overlay.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(overlay)
            NSLayoutConstraint.activate([
                overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                overlay.topAnchor.constraint(equalTo: view.topAnchor),
                overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
        }

        installOverlay(snapshot)
        resizeSnapshot = snapshot

        if !UIAccessibility.isReduceTransparencyEnabled {
            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .regular))
            installOverlay(blur)
            resizeBlur = blur
        }

        return snapshot
    }

    private func hideResizeSnapshot(_ snapshot: UIView?, animated: Bool) {
        guard let snapshot, resizeSnapshot === snapshot else { return }

        let blur = resizeBlur
        let removeSnapshot = { [weak self] in
            snapshot.removeFromSuperview()
            blur?.removeFromSuperview()
            if self?.resizeSnapshot === snapshot {
                self?.resizeSnapshot = nil
                self?.resizeBlur = nil
            }
        }

        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                snapshot.alpha = 0
                blur?.effect = nil
            } completion: { _ in
                removeSnapshot()
            }
        } else {
            removeSnapshot()
        }
    }

    private func updateSafeAreaInsets() {
        guard isLoaded else { return }

        let safeAreaInsets = actualSafeAreaInsets()
        guard safeAreaInsets != lastAppliedSafeAreaInsets else { return }
        lastAppliedSafeAreaInsets = safeAreaInsets

        let insets = safeAreaInsets.scale(by: view.contentScaleFactor)
        executor.runAsynchronously { core in
            core.setSafeAreaInsets(insets)
        }
    }

    private func actualSafeAreaInsets() -> UIEdgeInsets {
        guard #available(iOS 26, *),
              let verticalCornerAdaptedSafeAreaGuide,
              let horizontalCornerAdaptedSafeAreaGuide else {
            return view.safeAreaInsets
        }

        let verticalFrame = verticalCornerAdaptedSafeAreaGuide.layoutFrame
        let horizontalFrame = horizontalCornerAdaptedSafeAreaGuide.layoutFrame
        guard !verticalFrame.isEmpty, !horizontalFrame.isEmpty else {
            return view.safeAreaInsets
        }

        let verticalArea = verticalFrame.width * verticalFrame.height
        let horizontalArea = horizontalFrame.width * horizontalFrame.height
        let safeAreaFrame = verticalArea >= horizontalArea ? verticalFrame : horizontalFrame
        let bounds = view.bounds

        return UIEdgeInsets(
            top: safeAreaFrame.minY - bounds.minY,
            left: safeAreaFrame.minX - bounds.minX,
            bottom: bounds.maxY - safeAreaFrame.maxY,
            right: bounds.maxX - safeAreaFrame.maxX
        )
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)

        if #available(iOS 17, *) {
        } else {
            if traitCollection.displayScale != previousTraitCollection?.displayScale || traitCollection.preferredContentSizeCategory != previousTraitCollection?.preferredContentSizeCategory {
                displayScaleOrContentSizeCategoryChanged()
            }
        }
    }

    #if targetEnvironment(macCatalyst)
    @objc private func windowWillStartLiveResizing(_ notification: Notification) {
        guard let window = viewIfLoaded?.window?.nsWindow,
              notification.object as? NSObject === window else { return }

        _ = showResizeSnapshot()
    }

    @objc private func windowDidEndLiveResizing(_ notification: Notification) {
        guard let window = viewIfLoaded?.window?.nsWindow,
              notification.object as? NSObject === window else { return }

        hideResizeSnapshot(resizeSnapshot, animated: true)
    }
    #else
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)

        let snapshot = showResizeSnapshot()
        if !coordinator.animate(alongsideTransition: nil, completion: { [weak self] _ in
            self?.hideResizeSnapshot(snapshot, animated: true)
        }) {
            hideResizeSnapshot(snapshot, animated: false)
        }
    }
    #endif
}

extension CelestiaDisplayController {
    override func prepareGL(_ size: CGSize, samples: Int) -> Bool {
        _ = AppCore.initGL()

        var success = false
        var shouldRetry = true

        while !success && shouldRetry {
            self.dataDirectoryURL = userDefaults.currentDataDirectory()
            self.configFileURL = userDefaults.currentConfigFile()

            FileManager.default.changeCurrentDirectoryPath(self.dataDirectoryURL.url.path)
            AppCore.setLocaleDirectory(self.dataDirectoryURL.url.appendingPathComponent("locale").path)

            guard self.core.startSimulation(configFileName: self.configFileURL.url.path, extraDirectories: [UserDefaults.extraDirectory].compactMap{$0?.path}, luaHooks: resourceManager.installedLuaHooks(), meshLod: meshLod, progress: { (st) in
                delegate?.celestiaDisplayController(self, loadingStatusUpdated: st)
            }) else {
                shouldRetry = delegate?.celestiaDisplayControllerLoadingFailedShouldRetry(self) ?? false
                continue
            }

            if userDefaults.object(forKey: "sceneMSAA") == nil {
                userDefaults.set(userDefaults[.msaa] == true, forKey: "sceneMSAA")
            }
            guard self.core.startRenderer(shadowMapSize: userDefaults[.shadowMapSize] ?? 0, samples: userDefaults.bool(forKey: "sceneMSAA") ? 4 : 1, systemFonts: useSystemFonts) else {
                print("Failed to start renderer.")
                shouldRetry = delegate?.celestiaDisplayControllerLoadingFailedShouldRetry(self) ?? false
                continue
            }

            self.core.load(userDefaults, withAppDefaultsAtPath: Bundle.app.path(forResource: "defaults", ofType: "plist"))
            self.core.enableInteractionInertia = useInteractionInertia &&
                (userDefaults.object(forKey: "enableInteractionInertia") as? Bool ?? true)
            success = true
        }

        if !success {
            delegate?.celestiaDisplayControllerLoadingFailed(self)

            Task { @MainActor in
                stateManager.markAsInitialized(.failedToLoad)
            }
            return false
        }

        core.layoutDirection = isRTL ? .RTL : .LTR
        let (viewSpec, fonts, hasPendingRequests) = DispatchQueue.main.sync {
            return (getViewSpec(), getCustomFonts(), stateManager.hasPendingCelestiaRequests)
        }
        if let sensitivityValue: Double = userDefaults[UserDefaultsKey.pickSensitivity] {
            self.sensitivity = sensitivityValue
        }
        let sensitivity = self.sensitivity
        updateContentScale(viewSpec: viewSpec, sensitivity: sensitivity, core: core)

        if let fonts {
            if let normalFont = fonts.normal {
                core.setHudFont(normalFont.path, collectionIndex: normalFont.ttcIndex, fontSize: 9)
                core.setRendererFont(normalFont.path, collectionIndex: normalFont.ttcIndex, fontSize: 9, fontStyle: .normal)
            }
            if let boldFont = fonts.bold {
                core.setHudTitleFont(boldFont.path, collectionIndex: boldFont.ttcIndex, fontSize: 15)
                core.setRendererFont(boldFont.path, collectionIndex: boldFont.ttcIndex, fontSize: 15, fontStyle: .large)
            }
        }

        core.tick()
        core.start()
        lastFrameTimestamp = CACurrentMediaTime()

        if hasPendingRequests {
            core.cancelScript()
        }

        isLoaded = true
        delegate?.celestiaDisplayControllerLoadingSucceeded(self)

        Task { @MainActor in
            stateManager.markAsInitialized(.loaded(core))
        }
        return true
    }

    override func drawGL(_ size: CGSize, targetTimestamp: CFTimeInterval) {
        if size != currentSize {
            currentSize = size
            core.resize(to: currentSize)
        }

        // Keep both display deadlines and untimed frames on one monotonic timeline.
        let frameTimestamp = max(lastFrameTimestamp, targetTimestamp > 0 ? targetTimestamp : CACurrentMediaTime())
        core.tick(frameTimestamp - lastFrameTimestamp)
        lastFrameTimestamp = frameTimestamp
        core.draw()
    }
}

private extension AppCore {
    func setSafeAreaInsets(_ safeAreaInsets: UIEdgeInsets) {
        setSafeAreaInsets(left: safeAreaInsets.left, top: safeAreaInsets.top, right: safeAreaInsets.right, bottom: safeAreaInsets.bottom)
    }
}

extension CelestiaDisplayController {
    private struct ViewSpec {
        let viewSafeAreaInsets: UIEdgeInsets
        let viewScale: CGFloat
        let applicationScalingFactor: CGFloat
        let textScaleFactor: CGFloat
    }

    private func displayScaleOrContentSizeCategoryChanged() {
        guard isLoaded else { return }

        let viewSpec = getViewSpec()
        let core = self.core
        let executor = self.executor
        let sensitivity = self.sensitivity
        executor.runAsynchronously { _ in
            self.updateContentScale(viewSpec: viewSpec, sensitivity: sensitivity, core: core)
        }
    }

    private func getViewSpec() -> ViewSpec {
        let requestedScale: Int = userDefaults[.renderingScale] ?? 0
        let viewScale = (1...4).contains(requestedScale) ? CGFloat(requestedScale) : traitCollection.displayScale
        self.view.contentScaleFactor = viewScale
        var applicationScalingFactor: CGFloat = 1.0

        #if targetEnvironment(macCatalyst)
        applicationScalingFactor = MacBridge.catalystScaleFactor
        #else
        applicationScalingFactor = ProcessInfo.processInfo.isiOSAppOnMac ? 0.77 : 1
        #endif

        return ViewSpec(
            viewSafeAreaInsets: actualSafeAreaInsets(),
            viewScale: viewScale,
            applicationScalingFactor: applicationScalingFactor,
            textScaleFactor: UIFontMetrics.default.scaledValue(for: 10000, compatibleWith: traitCollection) / 10000
        )
    }

    private struct CustomFonts {
        let normal: CustomFont?
        let bold: CustomFont?
    }

    private func getCustomFonts() -> CustomFonts? {
        let hasCelestiaPlus = subscriptionManager.transactionInfo() != nil
        var customNormalFont: CustomFont?
        var customBoldFont: CustomFont?
        if hasCelestiaPlus {
            if let customNormalFontPath: String = userDefaults[UserDefaultsKey.normalFontPath] {
                let fontIndex: Int = userDefaults[UserDefaultsKey.normalFontIndex] ?? 0
                customNormalFont = CustomFont(path: customNormalFontPath, ttcIndex: fontIndex)
            }
            if let customBoldFontPath: String = userDefaults[UserDefaultsKey.boldFontPath] {
                let fontIndex: Int = userDefaults[UserDefaultsKey.boldFontIndex] ?? 0
                customBoldFont = CustomFont(path: customBoldFontPath, ttcIndex: fontIndex)
            }
        }
        return CustomFonts(normal: customNormalFont, bold: customBoldFont)
    }

    nonisolated private func updateContentScale(viewSpec: ViewSpec, sensitivity: CGFloat, core: AppCore) {
        core.screenDPI = Int(96.0 * viewSpec.viewScale / viewSpec.applicationScalingFactor)
        core.setSafeAreaInsets(viewSpec.viewSafeAreaInsets.scale(by: viewSpec.viewScale))
        core.setPickTolerance(sensitivity * viewSpec.viewScale / viewSpec.applicationScalingFactor)
        core.textScaleFactor = viewSpec.textScaleFactor
    }
}

extension CelestiaDisplayController {
    var targetGeometry: RenderingTargetGeometry {
        return RenderingTargetGeometry(size: view.frame.size, scale: view.contentScaleFactor)
    }
}

private extension UIEdgeInsets {
    func scale(by factor: CGFloat) -> UIEdgeInsets {
        return UIEdgeInsets(top: top * factor, left: left * factor, bottom: bottom * factor, right: right * factor)
    }
}
