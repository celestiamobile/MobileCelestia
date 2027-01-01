// MainViewController.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import CelestiaCore
import CelestiaFoundation
import CelestiaUI
import LinkPresentation
import MessageUI
import StoreKit
import UniformTypeIdentifiers
import UIKit

class MainViewController: UIViewController {
    enum LoadingStatus {
        case notLoaded
        case loading
        case loadingFailed
        case loaded
    }

    private enum Constants {
        static let feedbackEmailAddress = "celestia.mobile@outlook.com"
        static let feedbackGitHubLink = URL(string: "https://celestia.mobi/feedback")!
    }

    private(set) var celestiaController: CelestiaViewController!
    private lazy var loadingController = LoadingViewController(assetProvider: assetProvider)
    private lazy var actionViewController: ToolbarViewController = {
        let actions: [[AppToolbarAction]] = AppToolbarAction.persistentAction
        let controller = ToolbarViewController(actions: actions)
        controller.selectionHandler = { [weak self] action in
            guard let self, let ac = action as? AppToolbarAction else { return }
            self.toolbarActionSelected(ac)
        }
        #if !targetEnvironment(macCatalyst)
        controller.menuProvider = { [weak self, weak controller] action in
            guard let action = action as? AppToolbarAction, action == .share else { return nil }
            return UIMenu(children: [
                UIAction(title: CelestiaString("Share Image", comment: "Share a screenshot")) { _ in
                    controller?.dismiss(animated: true) { self?.shareImage() }
                },
                UIAction(title: CelestiaString("Share Transparent PNG", comment: "Share a screenshot with a transparent background")) { _ in
                    controller?.dismiss(animated: true) { self?.shareImage(transparent: true) }
                },
                UIAction(title: CelestiaString("Share URL", comment: "Share the current view URL")) { _ in
                    controller?.dismiss(animated: true) { self?.shareURL() }
                },
            ])
        }
        controller.modalPresentationStyle = .custom
        controller.transitioningDelegate = toolbarSlideInManager
        #endif
        return controller
    }()
    private var split: ToolbarSplitContainerController!

    private var status: LoadingStatus = .notLoaded
    private var retried: Bool = false

    #if !targetEnvironment(macCatalyst)
    private lazy var toolbarSlideInManager = PresentationManager(direction: UIView.userInterfaceLayoutDirection(for: self.view.semanticContentAttribute) == .rightToLeft ? .left : .right)
    private lazy var endSlideInManager = PresentationManager(direction: UIView.userInterfaceLayoutDirection(for: self.view.semanticContentAttribute) == .rightToLeft ? .left : .right, useSheetIfPossible: true)
    #endif

    private let core: AppCore
    private let executor: CelestiaExecutor
    private let userDefaults: UserDefaults
    private let pushManager: PushNotificationManager
    private let requestHandler = RequestHandlerImpl()
    private let assetProvider = CelestiaAssetProvider()
    private let stringProvider = CelestiaStringProvider()

    private let resourceManager: ResourceManager
    private lazy var addonUpdateManager = AddonUpdateManager(requestHandler: requestHandler, resourceManager: resourceManager)
    private let featureFlagsManager: FeatureFlagsManager
    private let featureFlags: FeatureFlags

    private var viewControllerStack: [UIViewController] = []

    #if !targetEnvironment(macCatalyst)
    private var currentWindowSceneForMirroring: UIWindowScene?
    private var externalDisplayAccessoryRegistration: Any?
    #endif

    private var urlToOpen: AppURL?

    private var bottomToolbar: BottomControlViewController?
    private var bottomToolbarSizeConstraints = [NSLayoutConstraint]()

    private lazy var subscriptionManager = SubscriptionManager(userDefaults: userDefaults, requestHandler: requestHandler)
    private var subscriptionUpdateTask: Task<Void, Error>?
    private var isObservingSubscriptionChange = false

    private lazy var commonWebActionHandler = { [weak self] (action: CommonWebViewController.WebAction, viewController: UIViewController) in
        guard let self else { return }
        switch action {
        case .showSubscription:
            self.showSubscription(for: viewController)
        case .ack:
            break
        }
    }

    init(initialURL: AppURL?, screen: UIScreen, core: AppCore, executor: CelestiaExecutor, userDefaults: UserDefaults, pushManager: PushNotificationManager) {
        self.core = core
        self.executor = executor
        self.userDefaults = userDefaults
        self.resourceManager = ResourceManager(extraAddonDirectory: UserDefaults.extraAddonDirectory, extraScriptDirectory: UserDefaults.extraScriptDirectory, extraHookDirectory: UserDefaults.extraHookDirectory, userDefaults: userDefaults)
        self.pushManager = pushManager

        #if os(visionOS)
        let platform = "visionos"
        #else
        #if targetEnvironment(macCatalyst)
        let platform = "catalyst"
        #else
        let platform = "ios"
        #endif
        #endif
        featureFlagsManager = FeatureFlagsManager(requestHandler: requestHandler, userDefaults: userDefaults, platform: platform, bundle: Bundle.app)
        featureFlags = featureFlagsManager.flagsAtLaunch()

        super.init(nibName: nil, bundle: nil)

        celestiaController = CelestiaViewController(screen: screen, executor: executor, userDefaults: userDefaults, subscriptionManager: subscriptionManager, resourceManager: resourceManager, core: core, featureFlags: featureFlags)

        #if targetEnvironment(macCatalyst)
        let splitViewController = ToolbarSplitContainerController()
        #else
        let splitViewController = ToolbarSplitContainerController(style: .doubleColumn)
        #endif
        splitViewController.preferredDisplayMode = .secondaryOnly
        splitViewController.minimumPrimaryColumnWidth = ToolbarViewController.Constants.width
        splitViewController.maximumPrimaryColumnWidth = ToolbarViewController.Constants.width
        splitViewController.setSecondaryAndCompactViewController(celestiaController)

        split = splitViewController

        if let url = initialURL {
            receivedURL(url)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = UIView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        Task {
            await subscriptionManager.checkSubscriptionStatus()
        }
        subscriptionUpdateTask = subscriptionManager.checkPurchaseUpdates()

        view.backgroundColor = .systemBackground

        celestiaController.delegate = self
        install(split)

        install(loadingController)

        NotificationCenter.default.addObserver(self, selector: #selector(newURLOpened(_:)), name: newURLOpenedNotificationName, object: nil)
        #if !targetEnvironment(macCatalyst)
        NotificationCenter.default.addObserver(self, selector: #selector(newScreenConnected(_:)), name: newScreenConnectedNotificationName, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screenDisconnected(_:)), name: screenDisconnectedNotificationName, object: nil)
        // Beginning in iOS 27, the system only connects the noninteractive external-display
        // scene after the app registers a scene accessory for it. Earlier releases connect
        // this scene automatically via the Info.plist scene manifest.
        if #available(iOS 27, *) {
            let configuration = UISceneConfiguration()
            configuration.delegateClass = ExternalScreenSceneDelegate.self
            let accessory = UISceneAccessory.externalNonInteractive(sceneConfiguration: configuration)
            externalDisplayAccessoryRegistration = registerSceneAccessory(accessory)
        }
        #endif
        NotificationCenter.default.addObserver(self, selector: #selector(presentHelp), name: showHelpNotificationName, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(showSettings), name: showPreferencesNotificationName, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(requestOpenFile), name: requestOpenFileNotificationName, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuBarAction(_:)), name: menuBarActionNotificationName, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(requestRunScript(_:)), name: requestRunScriptNotificationName, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(requestOpenBookmark(_:)), name: requestOpenBookmarkNotificationName, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(requestSearch(_:)), name: requestSearchNotificationName, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        if !isObservingSubscriptionChange {
            isObservingSubscriptionChange = true
            subscriptionStatusChanged()
            NotificationCenter.default.addObserver(self, selector: #selector(subscriptionStatusChanged), name: .subscriptionStatusChanged, object: nil)
        }
    }

    override var prefersHomeIndicatorAutoHidden: Bool {
        if #available(anyAppleOS 26, *) {
            return false
        }
        return true
    }

    override var prefersStatusBarHidden: Bool {
        return true
    }

    override func updateViewConstraints() {
        if let bottomToolbar {
            let size = bottomToolbar.preferredContentSize
            if bottomToolbarSizeConstraints.isEmpty {
                bottomToolbarSizeConstraints = [
                    bottomToolbar.view.widthAnchor.constraint(equalToConstant: size.width),
                    bottomToolbar.view.heightAnchor.constraint(equalToConstant: size.height),
                ]
                NSLayoutConstraint.activate(bottomToolbarSizeConstraints)
            } else {
                bottomToolbarSizeConstraints[0].constant = size.width
                bottomToolbarSizeConstraints[1].constant = size.height
            }
        }
        super.updateViewConstraints()
    }

    override func preferredContentSizeDidChange(forChildContentContainer container: UIContentContainer) {
        super.preferredContentSizeDidChange(forChildContentContainer: container)

        guard container === bottomToolbar else {
            return
        }

        view.setNeedsUpdateConstraints()
        view.updateConstraintsIfNeeded()
    }

    #if !targetEnvironment(macCatalyst)
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        if let presentedViewController, presentedViewController.isAdaptiveBottomSheet {
            if view.frame.width > 1024 {
                presentedViewController.preferredContentSize = CGSize(width: 393, height: 393)
            } else {
                presentedViewController.preferredContentSize = CGSize(width: 320, height: 320)
            }
        }
    }
    #endif
}

extension MainViewController {
    @objc private func subscriptionStatusChanged() {
        #if !targetEnvironment(macCatalyst)
        let app = UIApplication.shared
        if app.supportsAlternateIcons, subscriptionManager.transactionInfo() == nil, app.alternateIconName != nil {
            app.setAlternateIconName(nil, completionHandler: nil)
        }
        #endif
    }
}

extension MainViewController {
    private func receivedURL(_ url: AppURL) {
        urlToOpen = url
    }

    @objc private func requestOpenFile() {
        let types = Set([UTType(filenameExtension: "cel"), UTType(filenameExtension: "celx"), UTType(exportedAs: "space.celestia.script")]).compactMap { $0 }
        let browser = UIDocumentPickerViewController(forOpeningContentTypes: types)
        browser.allowsMultipleSelection = false
        browser.delegate = self
        presentAfterDismissCurrent(browser, animated: true)
    }

    @objc private func newURLOpened(_ notification: Notification) {
        guard let url = notification.userInfo?[newURLOpenedNotificationURLKey] as? AppURL else { return }
        receivedURL(url)
        guard status == .loaded else { return }
        openURLOrScriptOrGreeting()
    }

    private func openURLOrScriptOrGreeting(prefersMediumDetent: Bool = false) {
        let onboardMessageDisplayed: Bool? = userDefaults[.onboardMessageDisplayed]
        if onboardMessageDisplayed == nil {
            userDefaults[.onboardMessageDisplayed] = true
            presentHelp(prefersMediumDetent: prefersMediumDetent)
            urlToOpen = nil
            return
        }

        let locale = AppCore.language
        if let urlToOpen {
            switch urlToOpen {
            case .celScript(let url):
                front?.showOption(CelestiaString("Run script?", comment: "Request user consent to run a script")) { [unowned self] (confirmed) in
                    guard confirmed else { return }
                    self.celestiaController.openURL(url)
                }
            case .celURL(let url):
                front?.showOption(CelestiaString("Open URL?", comment: "Request user consent to open a URL")) { [unowned self] (confirmed) in
                    guard confirmed else { return }
                    self.celestiaController.openURL(url)
                }
            case .windowURL(let windowURL, let source):
                switch windowURL {
                case .addon(let id):
                    Task {
                        do {
                            let item = try await requestHandler.getMetadata(id: id, language: locale)
                            let nav = ToolbarNavigationContainerController(rootViewController: ResourceItemViewController(executor: executor, resourceManager: resourceManager, item: item, requestHandler: requestHandler, actionHandler: commonWebActionHandler))
                            self.showViewController(nav, key: id, prefersMediumDetent: prefersMediumDetent, customToolbar: true)
                        } catch {}
                    }
                case .guide(let id):
                    let actionHandler: (CommonWebViewController.WebAction, UIViewController) -> Void
                    if source == .pushNotification {
                        actionHandler = { [weak self] action, viewController in
                            guard let self else { return }
                            if case let CommonWebViewController.WebAction.ack(ackID) = action, ackID == id {
                                self.userDefaults[.lastNewsID] = ackID
                                #if !targetEnvironment(macCatalyst)
                                self.pushManager.clearDeliveredArticleNotifications(articleID: ackID)
                                self.notifyPushManagerOfRegistrationStateChange()
                                #endif
                            } else {
                                self.commonWebActionHandler(action, viewController)
                            }
                        }
                    } else {
                        actionHandler = commonWebActionHandler
                    }
                    let vc = CommonWebViewController(executor: executor, resourceManager: resourceManager, url: .fromGuide(guideItemID: id, language: locale, subscriptionManager: subscriptionManager, collapseTitle: canUseNativeSheetNavigation), requestHandler: requestHandler, actionHandler: actionHandler, matchingQueryKeys: ["guide"], showsGuideHeader: true)
                    let nav = ToolbarNavigationContainerController(rootViewController: vc)
                    if !CommonWebViewController.supportsNativeGuideHeader {
                        nav.setNavigationBarHidden(true, animated: false)
                    }
                    showViewController(nav, key: id, prefersMediumDetent: prefersMediumDetent, titleVisible: CommonWebViewController.supportsNativeGuideHeader, customToolbar: CommonWebViewController.supportsNativeGuideHeader, nativeSheetTitle: CelestiaString("Guide", comment: "Fallback navigation title for a guide"))
                case let .object(path, action):
                    Task {
                        let selection: Selection? = await Task { @CelestiaActor in
                            let core = CelestiaActor.appCore
                            let selection = core.simulation.findObject(from: path)
                            guard !selection.isEmpty else { return nil }

                            if let action {
                                let objectAction = ObjectAction(action)
                                switch objectAction {
                                case .select:
                                    core.simulation.selection = selection
                                case let .wrapped(action):
                                    core.simulation.selection = selection
                                    core.receive(action)
                                default:
                                    break
                                }

                                // Already handled
                                return nil
                            }

                            return selection
                        }.value

                        guard let selection else { return }
                        self.showSelectionInfo(with: selection)
                    }
                case let .setTime(julianDay):
                    Task { @CelestiaActor in
                        CelestiaActor.appCore.simulation.julianDay = julianDay
                    }
                }
            }
            self.urlToOpen = nil
            return
        }

        // Check news
        Task { [weak self] in
            guard let self else { return }
            do {
                let item = try await self.requestHandler.getLatestMetadata(language: locale)
                if self.userDefaults[.lastNewsID] != item.id {
                    let vc = CommonWebViewController(
                        executor: self.executor,
                        resourceManager: self.resourceManager,
                        url: .fromGuide(guideItemID: item.id, language: locale, subscriptionManager: self.subscriptionManager, collapseTitle: self.canUseNativeSheetNavigation),
                        requestHandler: self.requestHandler,
                        actionHandler: { [weak self] action, viewController in
                        guard let self else { return }
                            if case let CommonWebViewController.WebAction.ack(id) = action, id == item.id {
                                self.userDefaults[.lastNewsID] = id
                                #if !targetEnvironment(macCatalyst)
                                self.pushManager.clearDeliveredArticleNotifications(articleID: id)
                                self.notifyPushManagerOfRegistrationStateChange()
                                #endif
                            } else {
                                self.commonWebActionHandler(action, viewController)
                            }
                        },
                        matchingQueryKeys: ["guide"],
                        showsGuideHeader: true
                    )
                    let nav = ToolbarNavigationContainerController(rootViewController: vc)
                    if !CommonWebViewController.supportsNativeGuideHeader {
                        nav.setNavigationBarHidden(true, animated: false)
                    }
                    self.showViewController(nav, key: item.id, prefersMediumDetent: prefersMediumDetent, titleVisible: CommonWebViewController.supportsNativeGuideHeader, customToolbar: CommonWebViewController.supportsNativeGuideHeader, nativeSheetTitle: CelestiaString("News", comment: "Fallback navigation title for news"))
                    return
                }
            } catch {}

            #if !targetEnvironment(macCatalyst)
            self.setUpPushNotificationsIfNeeded()
            #endif
        }
    }

    #if !targetEnvironment(macCatalyst)
    private func setUpPushNotificationsIfNeeded() {
        pushManager.presenter = { [weak self] in self?.front }
        pushManager.runFirstRunOrReregister()
    }

    private func notifyPushManagerOfRegistrationStateChange() {
        Task { await pushManager.register() }
    }
    #endif
}

extension MainViewController {
    override func copy(_ sender: Any?) {
        Task {
            let string = await executor.get { $0.currentURL }
            var item: [String: Any] = [UTType.utf8PlainText.identifier: string]
            if let url = URL(string: string) {
                item[UTType.url.identifier] = url
            }
            UIPasteboard.general.items = [item]
        }
    }

    override func find(_ sender: Any?) {
        showSearch()
    }

    override func paste(_ sender: Any?) {
        let pasteboard = UIPasteboard.general
        var celURL: String?
        if pasteboard.hasURLs {
            if let url = pasteboard.url, url.scheme == "cel" {
                celURL = url.absoluteString
            }
        } else if pasteboard.hasStrings {
            if let string = pasteboard.string, string.starts(with: "cel:") {
                celURL = string
            }
        }
        if let url = celURL {
            executor.runAsynchronously { $0.go(to: url) }
        }
    }

    override func validate(_ command: UICommand) {
        super.validate(command)
        if !core.isInitialized {
            if command.action == #selector(copy(_:)) || command.action == #selector(paste(_:)) {
                command.attributes.insert(.disabled)
            } else if command.action == #selector(find(_:)) {
                command.attributes.insert(.disabled)
            }
        }
    }

    @objc private func menuBarAction(_ notification: Notification) {
        guard let action = notification.userInfo?[menuBarActionNotificationKey] as? MenuBarAction else {
            return
        }
        switch action {
        case .captureImage(let transparent):
            shareImage(transparent: transparent)
        case .showAbout:
            let vc = AboutViewController(bundle: .app, assetProvider: assetProvider, userDefaults: userDefaults)
            showViewController(ToolbarNavigationContainerController(rootViewController: vc), customToolbar: true)
        case .selectSol:
            Task {
                await executor.receive(.home)
            }
        case .showSearch:
            showSearch()
        case .showGoto:
            presentGoTo()
        case .centerSelection:
            Task {
                await executor.receive(.center)
            }
        case .followSelection:
            Task {
                await executor.receive(.follow)
            }
        case .trackSelection:
            Task {
                await executor.receive(.track)
            }
        case .syncOrbitSelection:
            Task {
                await executor.receive(.syncOrbit)
            }
        case .gotoSelection:
            Task {
                await executor.receive(.goTo)
            }
        case .showFlightMode:
            showViewController(ToolbarNavigationContainerController(rootViewController: ObserverModeViewController(executor: executor)), customToolbar: true)
        case .showStarBrowser:
            showBrowser()
        case .showEclipseFinder:
            presentEventFinder()
        case .tenTimesFaster:
            Task {
                await executor.receive(.faster)
            }
        case .tenTimesSlower:
            Task {
                await executor.receive(.slower)
            }
        case .freezeTime:
            Task {
                await executor.receive(.playpause)
            }
        case .realTime:
            Task {
                await executor.receive(.realTime)
            }
        case .reverseTime:
            Task {
                await executor.receive(.reverse)
            }
        case .currentTime:
            Task {
                await executor.receive(.currentTime)
            }
        case .showTimeSetting:
            showTimeSettings()
        case .splitHorizontally:
            Task {
                await executor.run { $0.charEnter(18) }
            }
        case .splitVertically:
            Task {
                await executor.run { $0.charEnter(21) }
            }
        case .deleteActiveView:
            Task {
                await executor.run { $0.charEnter(127) }
            }
        case .deleteOtherViews:
            Task {
                await executor.run { $0.charEnter(4) }
            }
        case .runDemo:
            Task {
                await executor.run { $0.runDemo() }
            }
        case .showOpenGLInfo:
            Task {
                let executor = self.executor
                let renderInfo = await executor.get {
                    executor.makeRenderContextCurrent()
                    return $0.renderInfo
                }
                let vc = TextViewController(title: CelestiaString("OpenGL Info", comment: ""), text: renderInfo)
                showViewController(ToolbarNavigationContainerController(rootViewController: vc), customToolbar: true)
            }
        case .getAddons:
            showOnlineAddons(category: nil)
        case .showInstalledAddons:
            presentInstalledAddons()
        case .addBookmark:
            Task {
                guard let currentBookmark = await executor.get({ $0.currentBookmark }) else { return }
                storeBookmarks(readBookmarks() + [currentBookmark])
                UIMenuSystem.main.setNeedsRebuild()
            }
        case .organizeBookmarks:
            presentFavorite(.bookmarks)
        case .reportBug:
            reportBug()
        case .suggestFeature:
            suggestFeature()
        case .celestiaPlus:
            showSubscription()
        case .getInfo:
            Task {
                let selection = await executor.get({ $0.simulation.selection })
                guard !selection.isEmpty else { return }
                showSelectionInfo(with: selection)
            }
        case .openAddonFolder:
            openFolder(UserDefaults.extraAddonDirectory)
        case .openScriptFolder:
            openFolder(UserDefaults.extraScriptDirectory)
        }
    }

    @objc private func requestRunScript(_ notification: Notification) {
        guard let script = notification.userInfo?[requestRunScriptNotificationKey] as? Script else { return }

        celestiaController.openURL(URL(fileURLWithPath: script.filename))
    }

    @objc private func requestOpenBookmark(_ notification: Notification) {
        guard let bookmark = notification.userInfo?[requestOpenBookmarkNotificationKey] as? BookmarkNode else { return }
        guard let url = URL(string: bookmark.url) else { return }

        celestiaController.openURL(url)
    }

    @objc private func requestSearch(_ notification: Notification) {
        guard let term = notification.userInfo?[requestSearchNotificationTermKey] as? String else { return }
        showSearch(initialTerm: term)
    }

    private func openFolder(_ url: URL?) {
        #if targetEnvironment(macCatalyst)
        guard let url else { return }
        MacBridge.openFolderURL(url)
        #endif
    }
}

extension MainViewController {
    #if !targetEnvironment(macCatalyst)
    @objc private func newScreenConnected(_ notification: Notification) {
        guard let windowScene = notification.object as? UIWindowScene else { return }
        // Avoid handling connecting to a new screen when we are working on a screen already
        guard currentWindowSceneForMirroring == nil else { return }

        currentWindowSceneForMirroring = windowScene
        showOption(
            CelestiaString("External screen connected", comment: ""),
            message: CelestiaString("An external screen is connected, do you want to display Celestia on the external screen?", comment: "")
        ) { [weak self] choice in
            guard choice, let self = self else { return }
            self.currentWindowSceneForMirroring = nil

            guard self.celestiaController.move(to: windowScene) else {
                self.showError(CelestiaString("Failed to connect to the external screen.", comment: ""))
                return
            }
        }
    }

    @objc private func screenDisconnected(_ notification: Notification) {
        guard let windowScene = notification.object as? UIWindowScene else { return }

        if windowScene == currentWindowSceneForMirroring {
            // The screen we are asking to connect is disconnected, dismiss
            // the presented alert controller
            dismiss(animated: true, completion: nil)
            currentWindowSceneForMirroring = nil
            return
        }

        guard celestiaController.isMirroring else {
            // Not mirroring, ignore
            return
        }

        guard windowScene.screen == celestiaController.displayScreen else {
            // Not the screen we expected
            return
        }

        guard celestiaController.moveBack(from: windowScene.screen) else {
            // Unable to move back from the screen
            return
        }
    }
    #endif
}

extension MainViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }

        #if targetEnvironment(macCatalyst)
        MacBridge.addRecentURL(url)
        #endif

        var resultURL: URL?
        if url.startAccessingSecurityScopedResource() {
            if let tempDirectory = try? URL.temp(for: url) {
                var tempURL = tempDirectory.appendingPathComponent(UUID().uuidString)
                let fileExtension = url.pathExtension
                if !fileExtension.isEmpty {
                    tempURL = tempURL.appendingPathExtension(fileExtension)
                }
                do {
                    try FileManager.default.copyItem(at: url, to: tempURL)
                    resultURL = tempURL
                } catch {}
            }
            url.stopAccessingSecurityScopedResource()
        }
        guard let resultURL else { return }

        urlToOpen = .celScript(url: resultURL)
        openURLOrScriptOrGreeting()
    }
}

extension MainViewController: CelestiaControllerDelegate {
    func celestiaController(_ celestiaController: CelestiaViewController, loadingStatusUpdated status: String) {
        loadingController.update(with: String.localizedStringWithFormat(CelestiaString("Loading: %@", comment: "Celestia initialization, loading file"), status))
    }

    func celestiaController(_ celestiaController: CelestiaViewController, loadingFailedShouldRetry shouldRetry: @escaping (Bool) -> Void) {
        if retried {
            shouldRetry(false)
            return
        }
        showError(CelestiaString("Error Loading Data", comment: ""), detail: CelestiaString("Error loading data, fallback to original configuration.", comment: ""))
        retried = true
        userDefaults.saveConfigFile(nil)
        userDefaults.saveDataDirectory(nil)
        shouldRetry(true)
    }

    func celestiaControllerLoadingFailed(_ celestiaController: CelestiaViewController) {
        self.status = .loadingFailed
        self.loadingController.update(with: CelestiaString("Loading Celestia failed…", comment: "Celestia loading failed"))
    }

    func celestiaControllerLoadingSucceeded(_ celestiaController: CelestiaViewController) {
        self.status = .loaded
        self.loadingController.remove()
        #if targetEnvironment(macCatalyst)
        let sidebarNavigation = split.setSidebarViewController(actionViewController)
        sidebarNavigation.view.frame = CGRect(
            x: 0,
            y: 0,
            width: ToolbarViewController.Constants.width,
            height: split.view.bounds.height
        )
        sidebarNavigation.view.layoutIfNeeded()
        setupTouchBar()
        #endif
        UIMenuSystem.main.setNeedsRebuild()
        UIApplication.shared.isIdleTimerDisabled = true

        openURLOrScriptOrGreeting(prefersMediumDetent: true)

        Task {
            await featureFlagsManager.update(language: AppCore.language)
        }
    }

    func celestiaControllerRequestShowActionMenu(_ celestiaController: CelestiaViewController) {
        #if targetEnvironment(macCatalyst)
        split.preferredDisplayMode = .oneBesideSecondary
        #else
        guard presentedViewController != actionViewController, !actionViewController.isBeingPresented else { return }
        presentAfterDismissCurrent(actionViewController, animated: true)
        #endif
    }

    func celestiaControllerRequestShowSearch(_ celestiaController: CelestiaViewController) {
        showSearch()
    }

    func celestiaController(_ celestiaController: CelestiaViewController, requestShowInfoWithSelection selection: Selection) {
        guard !selection.isEmpty else { return }
        showSelectionInfo(with: selection)
    }

    func celestiaController(_ celestiaController: CelestiaViewController, requestShowSubsystemWithSelection selection: Selection) {
        guard !selection.isEmpty else { return }
        showSubsystem(with: selection)
    }

    func celestiaController(_ celestiaController: CelestiaViewController, requestWebInfo webURL: URL) {
        showWeb(webURL)
    }

    func celestiaControllerCanAcceptKeyEvents(_ celestiaController: CelestiaViewController) -> Bool {
        #if targetEnvironment(macCatalyst)
        if traitCollection.activeAppearance != .active {
            return false
        }
        #endif
        return presentedViewController == nil
    }

    func celestiaControllerRequestGo(_ celestiaController: CelestiaViewController) {
        Task {
            await executor.receive(.goTo)
        }
    }

    private func toolbarActionSelected(_ action: AppToolbarAction) {
        switch action {
        case .setting:
            showSettings()
        case .search:
            showSearch()
        case .browse:
            showBrowser()
        case .time:
            presentTimeToolbar()
        case .script:
            presentScriptToolbar()
        case .camera:
            presentCameraControl()
        case .share:
            presentShare()
        case .favorite:
            presentFavorite(.main)
        case .help:
            presentHelp()
        case .home:
            Task {
                await executor.receive(.home)
            }
        case .event:
            presentEventFinder()
        case .addons:
            presentInstalledAddons()
        case .download:
            showOnlineAddons(category: nil)
        case .paperplane:
            presentGoTo()
        case .speedometer:
            presentSpeedControl()
        case .newsarchive:
            let baseURL = "https://celestia.mobi/news"
            var components = URLComponents(string: baseURL)!
            components.queryItems = [
                URLQueryItem(name: "lang", value: AppCore.language),
            ]
            let url = components.url!
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        case .feedback:
            sendFeedback()
        case .plus:
            showSubscription()
        }
    }

    private func showSubscription(for viewController: UIViewController? = nil) {
        #if !APPSTORE_BUILD
        #else
        let vc = SubscriptionManagerViewController(subscriptionManager: subscriptionManager, assetProvider: assetProvider, stringProvider: stringProvider)
        let nav = ToolbarNavigationContainerController(rootViewController: vc)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        nav.navigationBar.standardAppearance = appearance
        nav.navigationBar.scrollEdgeAppearance = appearance
        nav.navigationBar.compactAppearance = appearance
        nav.navigationBar.compactScrollEdgeAppearance = appearance
        showViewController(nav, key: String(describing: type(of: vc)), customToolbar: true)
        #endif
    }

    private func showOnlineAddons(category: CategoryInfo?) {
        showViewController(ResourceCategoriesViewController(category: category, executor: executor, resourceManager: resourceManager, subscriptionManager: subscriptionManager, requestHandler: requestHandler, actionHandler: commonWebActionHandler), key: category?.category, customToolbar: true)
    }

    private func sendFeedback() {
        showSelection(nil, options: [
            CelestiaString("Report a Bug", comment: ""),
            CelestiaString("Suggest a Feature", comment: ""),
        ], source: nil) { [weak self] index in
            guard let self, let index else { return }
            if index == 1 {
                self.suggestFeature()
            } else {
                self.reportBug()
            }
        }
    }

    private func reportBug() {
        guard MFMailComposeViewController.canSendMail() else {
            reportBugSuggestFeatureFallback()
            return
        }
        Task {
            do {
                try await reportBugAsync()
            } catch {
                reportBugSuggestFeatureFallback()
            }
        }
    }

    private func reportBugAsync() async throws {
        let parentURL = try URL.temp().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: parentURL, withIntermediateDirectories: true)

        let screenshotURL = parentURL.appendingPathComponent("screenshot.png")
        let executor = self.executor


        let (renderInfo, url, screenshotSuccess) = await executor.get { core in
            nonisolated(unsafe) var renderInfo = ""
            nonisolated(unsafe) var success = false
            let url = core.currentURL
            executor.prepare {
                renderInfo = core.renderInfo
                core.draw()
            } resolve: {
                success = core.screenshot(to: screenshotURL.path, type: .PNG)
            }
            return (renderInfo, url, success)
        }
        let imageData = screenshotSuccess ? try? Data(contentsOf: screenshotURL) : nil
        let addonInfo = resourceManager.installedResources().map { "\($0.name)/\($0.id)" }.joined(separator: "\n")

        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = self
        vc.setToRecipients([Constants.feedbackEmailAddress])
        vc.setSubject(CelestiaString("Bug report for Celestia", comment: "Default email title for bug report"))
        vc.setMessageBody(CelestiaString("Please describe the issue and repro steps, if known.", comment: "Default email body for bug report"), isHTML: false)
        if let imageData {
            vc.addAttachmentData(imageData, mimeType: "image/png", fileName: "screenshot.png")
        }
        if let urlInfoData = url.data(using: .utf8) {
            vc.addAttachmentData(urlInfoData, mimeType: "text/plain", fileName: "urlinfo.txt")
        }
        if let renderInfoData = renderInfo.data(using: .utf8) {
            vc.addAttachmentData(renderInfoData, mimeType: "text/plain", fileName: "renderinfo.txt")
        }
        if let addonInfoData = addonInfo.data(using: .utf8) {
            vc.addAttachmentData(addonInfoData, mimeType: "text/plain", fileName: "addoninfo.txt")
        }

        if let (transactionID, isSandbox, productType) = subscriptionManager.transactionInfo() {
            let info = "\(transactionID) \(isSandbox) \(productType.rawValue)"
            if let infoData = info.data(using: .utf8) {
                vc.addAttachmentData(infoData, mimeType: "text/plain", fileName: "transactionid.txt")
            }
        }

        let bundle = Bundle.app
        let device = UIDevice.current

        var sysName = utsname()
        uname(&sysName)
        let machineMirror = Mirror(reflecting: sysName.machine)
        let model = machineMirror.children.reduce(into: String()) { identifier, element in
          guard let value = element.value as? Int8, value != 0 else { return }
          identifier += String(UnicodeScalar(UInt8(value)))
        }

        #if targetEnvironment(macCatalyst)
        let os = "Mac"
        #else
        let os = ProcessInfo.processInfo.isiOSAppOnMac ? "Mac (iOS)" : "iOS"
        #endif
        #if arch(x86_64)
        let arch = "x86_64"
        #elseif arch(arm64)
        let arch = "arm64"
        #endif
        let systemInfo =
"""
Application Version: \(bundle.shortVersion)(\(bundle.build))
Operating System: \(os)
Operating System Version: \(device.systemVersion)
Operating System Architecture \(arch)
Device Model: \(model)
"""
        if let systemInfoData = systemInfo.data(using: .utf8) {
            vc.addAttachmentData(systemInfoData, mimeType: "text/plain", fileName: "systeminfo.txt")
        }
        presentAfterDismissCurrent(vc, animated: true)
    }

    private func suggestFeature() {
        guard MFMailComposeViewController.canSendMail() else {
            reportBugSuggestFeatureFallback()
            return
        }
        Task {
            await suggestFeatureAsync()
        }
    }

    private func suggestFeatureAsync() async {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = self
        vc.setToRecipients([Constants.feedbackEmailAddress])
        vc.setSubject(CelestiaString("Feature suggestion for Celestia", comment: "Default email title for feature suggestion"))
        vc.setMessageBody(CelestiaString("Please describe the feature you want to see in Celestia.", comment: "Default email body for feature suggestion"), isHTML: false)
        if let (transactionID, isSandbox, productType) = subscriptionManager.transactionInfo() {
            let info = "\(transactionID) \(isSandbox) \(productType.rawValue)"
            if let infoData = info.data(using: .utf8) {
                vc.addAttachmentData(infoData, mimeType: "text/plain", fileName: "transactionid.txt")
            }
        }
        presentAfterDismissCurrent(vc, animated: true)
    }

    private func reportBugSuggestFeatureFallback() {
        UIApplication.shared.open(Constants.feedbackGitHubLink, options: [:], completionHandler: nil)
    }

    private func presentShare() {
        showSelection(nil, options: [CelestiaString("Image", comment: "Sharing option, image"), CelestiaString("URL", comment: "Sharing option, URL")], source: nil) { [weak self] index in
            guard let self = self, let index = index else { return }
            if index == 0 {
                self.shareImage()
            } else {
                self.shareURL()
            }
        }
    }

    private func shareImage(transparent: Bool = false) {
        let url: URL
        do {
            url = try URL.temp().appendingPathComponent("CelestiaScreenshot.png")
        } catch {
            showError(error.localizedDescription)
            return
        }
        let executor = self.executor
        Task {
            let success = await executor.get { core in
                let wasTransparent = core.transparentBackground
                if transparent {
                    core.transparentBackground = true
                }
                defer {
                    if transparent {
                        core.transparentBackground = wasTransparent
                    }
                }
                nonisolated(unsafe) var success = false
                executor.prepare {
                    core.draw()
                } resolve: {
                    success = core.screenshot(to: url.path, type: .PNG)
                }
                return success
            }

            if success {
                #if targetEnvironment(macCatalyst)
                self.saveFile(url)
                return
                #else
                if transparent {
                    self.showShareSheet(for: url)
                    return
                }
                if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                    try? FileManager.default.removeItem(at: url)
                    self.showShareSheet(for: image)
                    return
                }
                #endif
            }
            self.showError(CelestiaString("Unable to generate image.", comment: "Failed to generate an image for sharing"))
        }
    }

    private func shareURL() {
        Task {
            let (url, name) = await executor.get { core in
                let selection = core.simulation.selection
                let name = core.simulation.universe.name(for: selection)
                let url = core.currentURL
                return (url, name)
            }

            self.shareURL(url, placeholder: name)
        }
    }

    private func presentFavorite(_ root: FavoriteRoot) {
        let controller = FavoriteCoordinatorController(executor: executor, root: root, extraScriptDirectoryPathProvider: {
            return UserDefaults.extraScriptDirectory?.path
        }, selected: { [unowned self] object in
            if let url = object as? URL {
                self.celestiaController.openURL(url)
            } else if let destination = object as? Destination {
                self.executor.runAsynchronously { $0.simulation.goToDestination(destination) }
            }
        }, share: { object, viewController in
            guard let node = object as? BookmarkNode, node.isLeaf else { return }
            viewController.shareURL(node.url, placeholder: node.name)
        }, textInputHandler: { viewController, title, text in
            return await viewController.getTextInputDifferentiated(title, text: text)
        })
#if targetEnvironment(macCatalyst)
        showViewController(controller, macOSPreferredSize: CGSize(width: 700, height: 600), customToolbar: true)
#else
        showViewController(controller)
#endif
    }

    private func presentScriptToolbar() {
        Task {
            await presentActionToolbar(for: [CelestiaAction.playpause, .cancelScript].map { .toolbarAction($0) })
        }
    }

    private func presentTimeToolbar() {
        let layoutDirectionDependentActions: [ToolbarAction]
        if UIView.userInterfaceLayoutDirection(for: view.semanticContentAttribute) == .rightToLeft {
            layoutDirectionDependentActions = [
                CelestiaAction.faster,
                CelestiaAction.playpause,
                CelestiaAction.slower,
                CelestiaAction.reverse,
            ]
        } else {
            layoutDirectionDependentActions = [
                CelestiaAction.slower,
                CelestiaAction.playpause,
                CelestiaAction.faster,
                CelestiaAction.reverse,
            ]
        }
        Task {
            await presentActionToolbar(
                for: layoutDirectionDependentActions.map { .toolbarAction($0) },
                overflowActions: [
                    OverflowItem(title: CelestiaString("Settings", comment: ""), action: .custom(type: .showTimeSettings)),
                ]
            )
        }
    }

    private func hideBottomToolbar() async {
        if #available(iOS 26, *) {
            celestiaController.navigationController?.setToolbarHidden(true, animated: true)
            celestiaController.setToolbarItems([], animated: true)
            return
        }
        guard let bottomToolbar else { return }
        await UIViewPropertyAnimator.runningPropertyAnimator(withDuration: GlobalConstants.transitionDuration, delay: 0, options: [.curveLinear]) {
            bottomToolbar.view.alpha = 0
        }.addCompletion()
        bottomToolbar.remove()
        self.bottomToolbar = nil
        self.bottomToolbarSizeConstraints = []
    }

    private func handleToolbarActionTouchDown(action: ToolbarAction) {
        if let ac = action as? CelestiaContinuousAction {
            Task {
                await self.executor.run { core in
                    core.keyDown(ac.rawValue)
                }
            }
        }
    }

    private func handleToolbarActionTouchUp(inside: Bool, action: ToolbarAction) {
        if let ac = action as? CelestiaAction {
            if inside {
                Task {
                    await executor.receive(ac)
                }
            }
        } else if let ac = action as? CelestiaContinuousAction {
            Task {
                await executor.run { core in
                    core.keyUp(ac.rawValue)
                }
            }
        }
    }

    private func handleToolbarCustomAction(type: BottomControlAction.CustomActionType) {
        switch type {
        case .showTimeSettings:
            showTimeSettings()
        }
    }

    private func presentActionToolbar(for actions: [BottomControlAction], overflowActions: [OverflowItem] = []) async {
        if #available(iOS 26, *) {
            func createBarButtonItem(_ action: BottomControlViewController.Item) -> UIBarButtonItem {
                let item: UIBarButtonItem
                switch action {
                case let .toolbarAction(celestiaAction):
                    item = TouchDownUpBarButtonItem(image: action.image, touchDown: { [weak self] in
                        guard let self else { return }
                        self.handleToolbarActionTouchDown(action: celestiaAction)
                    }, touchUp: { [weak self] inside in
                        guard let self else { return }
                        self.handleToolbarActionTouchUp(inside: inside, action: celestiaAction)
                    })
                case .overflow:
                    item = UIBarButtonItem(image: action.image, menu: UIMenu(children: overflowActions.map({ item in
                        UIAction(title: item.title) { [weak self] _ in
                            guard let self else { return }
                            switch item.action {
                            case let .custom(type):
                                self.handleToolbarCustomAction(type: type)
                            case let .toolbarAction(action):
                                self.handleToolbarActionTouchDown(action: action)
                                self.handleToolbarActionTouchUp(inside: true, action: action)
                            }
                        }
                    }) + [UIAction(title: CelestiaString("Close", comment: ""), handler: { [weak self] _ in
                        guard let self else { return }
                        Task {
                            await self.hideBottomToolbar()
                        }
                    })]))
                case let .custom(type):
                    item = UIBarButtonItem(image: action.image, primaryAction: UIAction(handler: { [weak self] _ in
                        guard let self else { return }
                        self.handleToolbarCustomAction(type: type)
                    }))
                }
                item.accessibilityLabel = action.accessibilityLabel
                #if !targetEnvironment(macCatalyst) && !os(visionOS)
                if #available(anyAppleOS 27.1, *) {
                    item.axisBehavior = .horizontalOnly
                }
                #endif
                return item
            }

            celestiaController.setToolbarItems((actions.map { BottomControlViewController.Item($0) } + [.overflow]).map({ createBarButtonItem($0) }) + [.flexibleSpace()], animated: true)
            celestiaController.navigationController?.setToolbarHidden(false, animated: true)
            return
        }
        let newController = BottomControlViewController(actions: actions, overflowActions: overflowActions) { [weak self] in
            guard let self else { return }
            Task {
                await self.hideBottomToolbar()
            }
        }
        newController.touchUpHandler = { [weak self] action, inside in
            guard let self else { return }
            self.handleToolbarActionTouchUp(inside: inside, action: action)
        }
        newController.touchDownHandler = { [weak self] action in
            guard let self else { return }
            self.handleToolbarActionTouchDown(action: action)
        }
        newController.customActionHandler = { [weak self] type in
            guard let self else { return }
            self.handleToolbarCustomAction(type: type)
        }

        await hideBottomToolbar()

        addChild(newController)
        newController.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(newController.view)
        // fixed constraints
        NSLayoutConstraint.activate([
            newController.view.leadingAnchor.constraint(equalTo: celestiaController.view.safeAreaLayoutGuide.leadingAnchor),
            newController.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            newController.view.widthAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor, multiplier: 0.8)
        ])
        // other constraints are updated in `updateViewConstraints`
        newController.didMove(toParent: self)
        bottomToolbar = newController
        view.setNeedsUpdateConstraints()
        view.updateConstraintsIfNeeded()

        newController.view.alpha = 0
        await UIViewPropertyAnimator.runningPropertyAnimator(withDuration: GlobalConstants.transitionDuration, delay: 0, options: [.curveLinear]) {
            newController.view.alpha = 1.0
        }.addCompletion()
    }

    private func presentCameraControl() {
        #if !targetEnvironment(macCatalyst)
        let vc = CameraControlViewController(executor: executor, gyroscopeSettings: celestiaController.gyroscopeSettings)
        #else
        let vc = CameraControlViewController(executor: executor)
        #endif
        let controller = ToolbarNavigationContainerController(rootViewController: vc)
        showViewController(controller, customToolbar: true)
    }

    @objc private func presentHelp(prefersMediumDetent: Bool = false) {
        let vc = HelpViewController(executor: executor, resourceManager: resourceManager, requestHandler: requestHandler, assetProvider: assetProvider, actionHandler: commonWebActionHandler, collapseWebTitle: canUseNativeSheetNavigation)
        showViewController(vc, prefersMediumDetent: prefersMediumDetent, titleVisible: CommonWebViewController.supportsNativeGuideHeader, customToolbar: CommonWebViewController.supportsNativeGuideHeader, nativeSheetTitle: CelestiaString("Help", comment: "Navigation title for help"))
    }

    private func presentEventFinder() {
        showViewController(EventFinderCoordinatorViewController(executor: executor, eventHandler: { [weak self] eclipse, action in
            guard let self else { return }
            self.executor.runAsynchronously { $0.simulation.performEclipseAction(action, eclipse: eclipse) }
        }, textInputHandler: { viewController, title in
            return await viewController.getTextInputDifferentiated(title)
        }, dateInputHandler: { viewController, title, format in
            return await viewController.getDateInputDifferentiated(title, format: format)
        }), customToolbar: true)
    }

    private func presentInstalledAddons() {
        let controller = ResourceViewController(executor: executor, resourceManager: resourceManager, addonUpdateManager: addonUpdateManager, subscriptionManager: subscriptionManager, requestHandler: requestHandler, actionHandler: commonWebActionHandler) { [weak self] in
            guard let self else { return }
            self.showOnlineAddons(category: nil)
        } openSubscriptionManagement: { [weak self] viewController in
            guard let self else { return }
            self.showSubscription(for: viewController)
        }
        showViewController(controller, customToolbar: true)
    }

    private func presentGoTo() {
        showViewController(GoToContainerViewController(executor: executor, locationHandler: { [weak self] location in
            self?.executor.runAsynchronously { $0.simulation.go(to: location) }
        }, textInputHandler: { viewController, title, text, keyboardType in
            return await viewController.getTextInputDifferentiated(title, text: text, keyboardType: keyboardType)
        }), customToolbar: true)
    }

    private func presentSpeedControl() {
        let layoutDirectionDependentActions: [ToolbarAction]
        if UIView.userInterfaceLayoutDirection(for: view.semanticContentAttribute) == .rightToLeft {
            layoutDirectionDependentActions = [
                CelestiaContinuousAction.travelFaster,
                CelestiaContinuousAction.travelSlower,
            ]
        } else {
            layoutDirectionDependentActions = [
                CelestiaContinuousAction.travelSlower,
                CelestiaContinuousAction.travelFaster,
            ]
        }

        Task {
            await presentActionToolbar(
                for: layoutDirectionDependentActions.map { .toolbarAction($0) } + [.toolbarAction(CelestiaAction.stop), .toolbarAction(CelestiaAction.reverseSpeed)],
                overflowActions: [
                    CelestiaContinuousAction.f2,
                    CelestiaContinuousAction.f3,
                    CelestiaContinuousAction.f4,
                    CelestiaContinuousAction.f5,
                    CelestiaContinuousAction.f6,
                    CelestiaContinuousAction.f7,
                ].map { OverflowItem(title: $0.title ?? "", action: .toolbarAction($0)) }
            )
        }
    }

    private func showSelectionInfo(with selection: Selection) {
        let viewController = createSelectionInfoViewController(with: selection, showNavigationTitle: true, backgroundColor: .secondarySystemBackground)
        let nav = ToolbarNavigationContainerController(rootViewController: viewController)
        showViewController(nav, key: String(describing: type(of: viewController)), customToolbar: true)
    }

    private func createSelectionInfoViewController(with selection: Selection, showNavigationTitle: Bool, backgroundColor: UIColor) -> InfoViewController {
        let controller = InfoViewController(configuration: InfoViewController.Configuration(info: selection, core: core, showNavigationTitle: showNavigationTitle, backgroundColor: backgroundColor, openRelatedAddons: { [weak self] viewController, objectPath in
            guard let self else { return }
            guard self.subscriptionManager.transactionInfo() != nil else {
                viewController.showOption(
                    CelestiaString("Related Add-ons", comment: "Alert title for add-ons that are related to an object"),
                    message: CelestiaString("To access related add-ons, you need to have an active Celestia PLUS subscription.", comment: "Alert message for requiring Celestia PLUS to access add-ons that are related to an object"),
                    confirmButtonTitle: CelestiaString("Get Celestia PLUS", comment: "Action button to get Celestia PLUS"),
                    completion: { [weak self, weak viewController] selected in
                        guard let self, let viewController, selected else { return }
                        self.showSubscription(for: viewController)
                    }
                )
                return
            }

            let viewController = RelatedAddonsViewController(objectPath: objectPath, executor: self.executor, resourceManager: self.resourceManager, subscriptionManager: self.subscriptionManager, requestHandler: self.requestHandler, actionHandler: self.commonWebActionHandler)
            self.showViewController(viewController, key: objectPath, customToolbar: true)
        }))
        controller.selectionHandler = { [weak self] selection, action in
            guard let self else { return }
            switch action {
            case .subsystem:
                self.showSubsystem(with: selection)
            }
        }
        return controller
    }

    private func showWeb(_ url: URL) {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func showSubsystem(with selection: Selection) {
        guard selection.isSelectable, let entry = selection.object else { return }
        let browserItem = BrowserItem(name: core.simulation.universe.name(for: selection), alternativeName: nil, catEntry: entry, provider: core.simulation.universe)
        let controller = SubsystemBrowserCoordinatorViewController(item: browserItem, selection: { [unowned self] (selection) -> UIViewController in
            return self.createSelectionInfoViewController(with: selection, showNavigationTitle: true, backgroundColor: .systemBackground)
        }, showAddonCategory: { [weak self] category in
            guard let self else { return }
            self.showOnlineAddons(category: category)
        })
        showViewController(controller, customToolbar: true)
    }

    private func showTimeSettings() {
        let vc = TimeSettingViewController(dateInputHandler: { viewController, title, format in
            return await viewController.getDateInputDifferentiated(title, format: format)
        }) { viewController, title, keyboardType in
            return await viewController.getTextInputDifferentiated(title, keyboardType: keyboardType)
        }
        showViewController(ToolbarNavigationContainerController(rootViewController: vc), customToolbar: true)
    }

    @objc private func showSettings() {
        let executor = self.executor
        let settings = mainSetting(featureFlags: featureFlags)
        let controller = SettingsCoordinatorController(
            core: core,
            executor: executor,
            userDefaults: userDefaults,
            bundle: .app,
            defaultDataDirectory: UserDefaults.defaultDataDirectory,
            settings: settings,
            frameRateContext: FrameRateSettingContext(frameRateUserDefaultsKey: UserDefaultsKey.frameRate.rawValue),
            dataLocationContext: DataLocationSettingContext(
                userDefaults: userDefaults,
                dataDirectoryUserDefaultsKey: UserDefaultsKey.dataDirPath.rawValue,
                configFileUserDefaultsKey: UserDefaultsKey.configFile.rawValue,
                defaultDataDirectoryURL: UserDefaults.defaultDataDirectory,
                defaultConfigFileURL: UserDefaults.defaultConfigFile
            ),
            fontContext: FontSettingContext(
                normalFontPathKey: UserDefaultsKey.normalFontPath.rawValue,
                normalFontIndexKey: UserDefaultsKey.normalFontIndex.rawValue,
                boldFontPathKey: UserDefaultsKey.boldFontPath.rawValue,
                boldFontIndexKey: UserDefaultsKey.boldFontIndex.rawValue
            ),
            toolbarContext: ToolbarSettingContext(toolbarActionsKey: UserDefaultsKey.toolbarItems.rawValue),
            pushNotificationContext: PushNotificationSettingContext(saveHandler: { [weak self] in
                #if !targetEnvironment(macCatalyst)
                self?.notifyPushManagerOfRegistrationStateChange()
                #endif
            }),
            assetProvider: assetProvider,
            actionHandler: { [weak self]
                settingsAction in
                guard let self else { return }
                switch settingsAction {
                case .refreshFrameRate(let newFrameRate):
                    self.userDefaults[.frameRate] = newFrameRate
                    self.celestiaController.updateFrameRate(newFrameRate)
                }
            }, dateInputHandler: { viewController, title, format in
                return await viewController.getDateInputDifferentiated(title, format: format)
            }, textInputHandler: { viewController, title, keyboardType in
                return await viewController.getTextInputDifferentiated(title, keyboardType: keyboardType)
            }, rendererInfoProvider: {
                return await executor.get { core in
                    executor.makeRenderContextCurrent()
                    return core.renderInfo
                }
            }, screenProvider: { [weak self] in
                return self?.celestiaController.displayScreen
            }, subscriptionManager: subscriptionManager, openSubscriptionManagement: { [weak self] viewController in
                guard let self else { return }
                self.showSubscription(for: viewController)
            }
        )
        #if targetEnvironment(macCatalyst)
        showViewController(controller, macOSPreferredSize: CGSize(width: 700, height: 600), customToolbar: true)
        #else
        showViewController(controller)
        #endif
    }

    private func showSearch(initialTerm: String? = nil) {
        let controller = SearchCoordinatorController(executor: executor, initialSearchTerm: initialTerm) { [unowned self] info in
            return self.createSelectionInfoViewController(with: info, showNavigationTitle: false, backgroundColor: .systemBackground)
        }
        #if targetEnvironment(macCatalyst)
        showViewController(controller, customToolbar: true)
        #else
        showViewController(controller)
        #endif
    }

    private func showBrowser() {
        let controller = BrowserContainerViewController(assetProvider: assetProvider, selected: { [unowned self] (info) in
            return self.createSelectionInfoViewController(with: info, showNavigationTitle: true, backgroundColor: .systemBackground)
        }, showAddonCategory: { [weak self] category in
            guard let self else { return }
            self.showOnlineAddons(category: category)
        }, executor: executor)
        #if targetEnvironment(macCatalyst)
        showViewController(controller, macOSPreferredSize: CGSize(width: 700, height: 600), customToolbar: true)
        #else
        showViewController(controller)
        #endif
    }

    private func showViewController(_ viewController: UIViewController,
                                    key: String? = nil,
                                    prefersMediumDetent: Bool = false,
                                    macOSPreferredSize: CGSize = CGSize(width: 500, height: 600),
                                    titleVisible: Bool = true,
                                    customToolbar: Bool = false,
                                    nativeSheetTitle: String? = nil) {
        #if targetEnvironment(macCatalyst)
        PanelSceneDelegate.present(viewController, key: key, preferredSize: macOSPreferredSize, titleVisible: titleVisible, customToolbar: customToolbar)
        #else
        let preferredContentSize = view.frame.width > 1024 ? CGSize(width: 393, height: 393) : CGSize(width: 320, height: 320)
        viewController.preferredContentSize = preferredContentSize
        let controllerToPresent: UIViewController
        #if os(iOS)
        if canUseNativeSheetNavigation, viewController.sheetPresentationController != nil {
            controllerToPresent = viewController.prepareForNativeSheetPresentation(title: nativeSheetTitle)
        } else {
            controllerToPresent = viewController
        }
        #else
        controllerToPresent = viewController
        #endif
        controllerToPresent.isAdaptiveBottomSheet = true
        controllerToPresent.preferredContentSize = preferredContentSize
        if Self.canUseSystemSheetPresentationController, let sheet = controllerToPresent.sheetPresentationController {
            sheet.prefersGrabberVisible = true
            var detents: [UISheetPresentationController.Detent] = [.small(), .medium(), .large()]
            sheet.selectedDetentIdentifier = prefersMediumDetent ? .medium : .large
            sheet.largestUndimmedDetentIdentifier = .large
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
            if #available(iOS 27, *) {
                sheet.preferredPlacement = .leading
                if Self.canUseBarDetent, let barDetent = UISheetPresentationController.Detent.perform(NSSelectorFromString("_barDetent")).takeUnretainedValue() as? UISheetPresentationController.Detent {
                    detents.insert(barDetent, at: 0)
                    if let searchController = viewController as? SearchCoordinatorController {
                        searchController.searchActivationHandler = { [weak sheet] in
                            guard let sheet, sheet.selectedDetentIdentifier == barDetent.identifier else { return }
                            sheet.animateChanges {
                                sheet.selectedDetentIdentifier = .large
                            }
                        }
                    }
                }
            } else {
                sheet.setValue(1, forKey: "horizontalAlignment")
                sheet.setValue(true, forKey: "wantsBottomAttached")
                sheet.setValue(GlobalConstants.pageMediumMarginHorizontal, forKey: "marginInRegularWidthRegularHeight")
                sheet.setValue(GlobalConstants.pageMediumMarginHorizontal, forKey: "marginInCompactHeight")
            }
            sheet.detents = detents
        } else {
            controllerToPresent.modalPresentationStyle = .custom
            controllerToPresent.transitioningDelegate = endSlideInManager
        }

        presentAfterDismissCurrent(controllerToPresent, animated: true)
        #endif
    }

    private var canUseNativeSheetNavigation: Bool {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        return featureFlags.sheetCloseButton && Self.canUseSystemSheetPresentationController
        #else
        return false
        #endif
    }

    #if !targetEnvironment(macCatalyst)
    private static var _canUseSystemSheetPresentationController: Bool?
    private static var _canUseBarDetent: Bool?

    private static var canUseSystemSheetPresentationController: Bool {
        if let _canUseSystemSheetPresentationController {
            return _canUseSystemSheetPresentationController
        }

        func resolveValue() -> Bool {
            if #available(iOS 27, *) { return true }
            guard UISheetPresentationController.instancesRespond(to: NSSelectorFromString("_setHorizontalAlignment:")) else { return false }
            guard UISheetPresentationController.instancesRespond(to: NSSelectorFromString("_setWantsBottomAttached:")) else { return false }
            guard UISheetPresentationController.instancesRespond(to: NSSelectorFromString("_setMarginInRegularWidthRegularHeight:")) else { return false }
            guard UISheetPresentationController.instancesRespond(to: NSSelectorFromString("_setMarginInCompactHeight:")) else { return false }
            return true
        }

        let canUse = resolveValue()
        _canUseSystemSheetPresentationController = canUse
        return canUse
    }

    @available(iOS 27, *)
    private static var canUseBarDetent: Bool {
        if let _canUseBarDetent {
            return _canUseBarDetent
        }

        func resolveValue() -> Bool {
            return UISheetPresentationController.Detent.responds(to: NSSelectorFromString("_barDetent"))
        }

        let canUse = resolveValue()
        _canUseBarDetent = canUse
        return canUse
    }
    #endif
}

extension UIViewController {
    func presentAfterDismissCurrent(_ viewController: UIViewController, animated: Bool) {
        callAfterDismissCurrent(animated: animated) { [weak self] in
            self?.presentWithStatusBarWorkaround(viewController, animated: animated)
        }
    }
}

#if targetEnvironment(macCatalyst)
extension MainViewController {
    private func saveFile(_ url: URL) {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: false)
        picker.shouldShowFileExtensions = true
        picker.allowsMultipleSelection = false
        presentAfterDismissCurrent(picker, animated: true)
    }
}
#endif

#if targetEnvironment(macCatalyst)
extension MainViewController: NSToolbarDelegate {
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let action = AppToolbarAction(rawValue: itemIdentifier.rawValue) else { return nil }
        let toolbarItem = NSToolbarItem(itemIdentifier: itemIdentifier, barButtonItem: UIBarButtonItem())
        toolbarItem.label = action.title ?? ""
        toolbarItem.toolTip = action.title
        toolbarItem.image = action.toolBarImage
        toolbarItem.target = self
        toolbarItem.action = #selector(toolbarButtonItemClicked(_:))

        return toolbarItem
    }

    private func defaultToolbarIdentifiers() -> [NSToolbarItem.Identifier] {
        let rightActions: [AppToolbarAction] = [.share, .search]
        return
            [AppToolbarAction.browse, .favorite, .home, .paperplane].map { NSToolbarItem.Identifier($0.rawValue) } +
            [.flexibleSpace] +
            rightActions.map { NSToolbarItem.Identifier($0.rawValue) }
    }

    private func availableIdentifiers() -> [NSToolbarItem.Identifier] {
        let actions = AppToolbarAction.persistentAction.reduce([AppToolbarAction](), { $0 + $1 })
        return actions.map { NSToolbarItem.Identifier(rawValue: $0.rawValue) } + [.flexibleSpace, .space]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return defaultToolbarIdentifiers()
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return availableIdentifiers()
    }

    @objc private func toolbarButtonItemClicked(_ sender: NSToolbarItem) {
        guard let action = AppToolbarAction(rawValue: sender.itemIdentifier.rawValue) else { return }
        toolbarActionSelected(action)
    }
}

extension MainViewController: NSTouchBarDelegate {
    private func setupTouchBar() {
        touchBar = nil
    }

    override func makeTouchBar() -> NSTouchBar? {
        guard status == .loaded else { return nil }
        let tbar = NSTouchBar()
        tbar.defaultItemIdentifiers = availableIdentifiers().map { NSTouchBarItem.Identifier($0.rawValue) }
        tbar.delegate = self
        return tbar
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard let action = AppToolbarAction(rawValue: identifier.rawValue) else { return nil }
        if let image = action.touchBarImage {
            return NSButtonTouchBarItem(identifier: identifier, image: image, target: self, action: #selector(touchBarButtonItemClicked(_:)))
        }
        return NSButtonTouchBarItem(identifier: identifier, title: action.title ?? "", target: self, action: #selector(touchBarButtonItemClicked(_:)))
    }

    @objc private func touchBarButtonItemClicked(_ sender: NSTouchBarItem) {
        guard let action = AppToolbarAction(rawValue: sender.identifier.rawValue) else { return }
        toolbarActionSelected(action)
    }
}

extension AppToolbarAction {
    var touchBarImage: UIImage? {
        return toolBarImage
    }
}

extension AppToolbarAction {
    var toolBarImage: UIImage? {
        return image
    }
}
#endif

extension CelestiaAction: ToolbarAction {
    var title: String? {
        return description
    }
}

extension CelestiaContinuousAction: ToolbarAction {}

extension MainViewController: @preconcurrency MFMailComposeViewControllerDelegate {
    func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
        controller.dismiss(animated: true)
    }
}

#if targetEnvironment(macCatalyst)
extension MainViewController: ToolbarContainerViewController {
    var nsToolbar: NSToolbar? {
        get { split.nsToolbar }
        set { split.nsToolbar = newValue }
    }

    func updateToolbar(for viewController: UIViewController) {
        split.updateToolbar(for: viewController)
    }
}
#endif

struct CelestiaAssetProvider: AssetProvider {
    func image(for image: AssetImage) -> UIImage {
        return UIImage(resource: imageResource(for: image))
    }

    private func imageResource(for image: AssetImage) -> ImageResource {
        switch image {
        case .loadingIcon:
            .loadingIcon
        case .browserTabDso:
            if #available(iOS 26, *) {
                .symbolGalaxy
            } else {
                .browserTabDso
            }
        case .browserTabSso:
            if #available(iOS 26, *) {
                .symbolSun
            } else {
                .browserTabSso
            }
        case .browserTabStar:
            if #available(iOS 26, *) {
                .symbolStar
            } else {
                .browserTabStar
            }
        case .tutorialSwitchMode:
            .tutorialSwitchMode
        #if !targetEnvironment(macCatalyst)
        case .defaultIcon:
            .defaultIconPreview
        case .classicIcon:
            .classicIconPreview
        #endif
        }
    }
}

struct CelestiaStringProvider: StringProvider {
    func formattedPriceLine1(for product: Product, subscription: Product.SubscriptionInfo) async -> AttributedString {
        if let introductoryOffer = subscription.introductoryOffer, await subscription.isEligibleForIntroOffer {
            let period = Period(period: introductoryOffer.period)
            let actualValue = period.value * introductoryOffer.periodCount
            return switch period.unit {
            case .day:
                AttributedString(localized: "\(displayCyclePrice(displayPrice: introductoryOffer.displayPrice, price: introductoryOffer.price, period: period)) for ^[\(actualValue) day](inflect: true)")
            case .week:
                AttributedString(localized: "\(displayCyclePrice(displayPrice: introductoryOffer.displayPrice, price: introductoryOffer.price, period: period)) for ^[\(actualValue) week](inflect: true)")
            case .month:
                AttributedString(localized: "\(displayCyclePrice(displayPrice: introductoryOffer.displayPrice, price: introductoryOffer.price, period: period)) for ^[\(actualValue) month](inflect: true)")
            case .year:
                AttributedString(localized: "\(displayCyclePrice(displayPrice: introductoryOffer.displayPrice, price: introductoryOffer.price, period: period)) for ^[\(actualValue) year](inflect: true)")
            @unknown default:
                fatalError()
            }
        } else {
            return displayCyclePrice(displayPrice: product.displayPrice, price: product.price, period: Period(period: subscription.subscriptionPeriod))
        }
    }

    func formattedPriceLine2(for product: Product, subscription: Product.SubscriptionInfo) async -> AttributedString? {
        if subscription.introductoryOffer != nil, await subscription.isEligibleForIntroOffer {
            return AttributedString(localized: "then \(displayCyclePrice(displayPrice: product.displayPrice, price: product.price, period: Period(period: subscription.subscriptionPeriod))) thereafter")
        } else {
            return nil
        }
    }

    func formattedLifetimePrice(for product: Product) async -> AttributedString {
        return AttributedString(product.displayPrice)
    }

    private func displayCyclePrice(displayPrice: String, price: Decimal, period: Period) -> AttributedString {
        if price == 0 {
            return AttributedString(CelestiaString("Free", comment: "Subscription price indicating the subscription is free"))
        }
        if period.value == 1 {
            return switch period.unit {
            case .day:
                AttributedString(localized: "\(displayPrice)/day")
            case .week:
                AttributedString(localized: "\(displayPrice)/week")
            case .month:
                AttributedString(localized: "\(displayPrice)/mo")
            case .year:
                AttributedString(localized: "\(displayPrice)/year")
            @unknown default:
                fatalError()
            }
        }
        return switch period.unit {
        case .day:
            AttributedString(localized: "\(displayPrice) every ^[\(period.value) day](inflect: true)")
        case .week:
            AttributedString(localized: "\(displayPrice) every ^[\(period.value) week](inflect: true)")
        case .month:
            AttributedString(localized: "\(displayPrice) every ^[\(period.value) month](inflect: true)")
        case .year:
            AttributedString(localized: "\(displayPrice) every ^[\(period.value) year](inflect: true)")
        @unknown default:
            fatalError()
        }
    }

    private struct Period {
        let unit: Product.SubscriptionPeriod.Unit
        let value: Int

        init(period: Product.SubscriptionPeriod) {
            if period.unit == .day, period.value == 7 {
                unit = .week
                value = 1
            } else {
                unit = period.unit
                value = period.value
            }
        }
    }
}

#if !targetEnvironment(macCatalyst)
extension UISheetPresentationController.Detent {
    static let smallIdentifier = Identifier("\(Bundle.app.bundleIdentifier!).detents.small")

    static func small() -> UISheetPresentationController.Detent {
        return custom(identifier: smallIdentifier) { context in
            guard let value = UISheetPresentationController.Detent.medium().resolvedValue(in: context) else { return nil }
            return value / 2
        }
    }
}

private struct UIViewControllerAssociatedKeys {
    @MainActor
    static var isAdaptiveBottomSheet: UInt8 = 0
}

extension UIViewController {
    public var isAdaptiveBottomSheet: Bool {
      get {
        objc_getAssociatedObject(self, &UIViewControllerAssociatedKeys.isAdaptiveBottomSheet) as? Bool ?? false
      }
      set {
          objc_setAssociatedObject(self, &UIViewControllerAssociatedKeys.isAdaptiveBottomSheet, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
      }
    }
}
#endif
