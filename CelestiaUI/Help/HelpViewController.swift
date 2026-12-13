// HelpViewController.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import CelestiaCore
import UIKit

public final class HelpViewController: UIViewController {
    private let executor: AsyncProviderExecutor
    private let resourceManager: ResourceManager
    private let actionHandler: ((CommonWebViewController.WebAction, UIViewController) -> Void)?
    private let requestHandler: RequestHandler
    private let assetProvider: AssetProvider
    private let collapseWebTitle: Bool

    private lazy var nav: ToolbarNavigationContainerController = {
        let url = URL.fromGuideShort(path: "/help/welcome", language: AppCore.language, shareable: false, collapseTitle: collapseWebTitle)
        let assetProvider = self.assetProvider
        let vc = FallbackWebViewController(executor: executor, resourceManager: resourceManager, url: url, requestHandler: requestHandler, actionHandler: actionHandler, showsGuideHeader: true, fallbackViewControllerCreator: OnboardViewController(assetProvider: assetProvider) { [weak self] action in
            guard let self else { return }
            switch action {
            case .tutorial(let tutorial):
                switch tutorial {
                case .runDemo:
                    Task {
                        await self.executor.run { $0.runDemo() }
                    }
                }
            case .url(let url):
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        })
        vc.title = CelestiaString("Welcome to Celestia", comment: "Welcome message")
        let nav = ToolbarNavigationContainerController(rootViewController: vc)
        if !CommonWebViewController.supportsNativeGuideHeader {
            nav.setNavigationBarHidden(true, animated: false)
        }

        return nav
    }()

    public init(executor: AsyncProviderExecutor, resourceManager: ResourceManager, requestHandler: RequestHandler, assetProvider: AssetProvider, actionHandler: ((CommonWebViewController.WebAction, UIViewController) -> Void)?, collapseWebTitle: Bool = false) {
        self.assetProvider = assetProvider
        self.collapseWebTitle = collapseWebTitle
        self.executor = executor
        self.resourceManager = resourceManager
        self.actionHandler = actionHandler
        self.requestHandler = requestHandler
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()

        install(nav)
        observeWindowTitle(for: nav)
    }

    public override var minimumSheetHeight: CGFloat {
        return nav.minimumSheetHeight
    }
}

#if targetEnvironment(macCatalyst)
extension HelpViewController: ToolbarContainerViewController {
    public var nsToolbar: NSToolbar? {
        get { nav.nsToolbar }
        set { nav.nsToolbar = newValue }
    }

    public func updateToolbar(for viewController: UIViewController) {
        nav.updateToolbar(for: viewController)
    }
}
#endif

#if os(iOS) && !targetEnvironment(macCatalyst)
extension HelpViewController: NativeSheetPresentationContainer {
    public var nativeSheetContentController: UIViewController {
        loadViewIfNeeded()
        return nav
    }
}
#endif
