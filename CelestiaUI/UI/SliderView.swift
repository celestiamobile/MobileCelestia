// SliderView.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import UIKit

public struct SliderConfiguration: UIContentConfiguration {
    public var listContent: UIListContentConfiguration
    public var caption: String?
    public var value: Double
    public var valueChanged: (Double) -> Void

    public init(listContent: UIListContentConfiguration, caption: String? = nil, value: Double, valueChanged: @escaping (Double) -> Void) {
        self.listContent = listContent
        self.caption = caption
        self.value = value
        self.valueChanged = valueChanged
    }

    public func makeContentView() -> any UIView & UIContentView {
        return SliderView(configuration: self)
    }
    
    public func updated(for state: any UIConfigurationState) -> SliderConfiguration {
        return self
    }
}

public class SliderView: UIView, UIContentView {
    private var currentConfiguration: SliderConfiguration!

    private let listContentView: UIListContentView
    private let captionView = UIListContentView(configuration: .celestiaCell())
    private let bottomContainer = UIStackView()
    private lazy var slider = UISlider()

    public var configuration: UIContentConfiguration {
        get {
            currentConfiguration
        }
        set {
            guard let newConfiguration = newValue as? SliderConfiguration else {
                return
            }

            apply(configuration: newConfiguration)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    init(configuration: SliderConfiguration) {
        listContentView = UIListContentView(configuration: configuration.listContent)

        super.init(frame: .zero)

        setUp()
        apply(configuration: configuration)
    }

    private func setUp() {
        preservesSuperviewLayoutMargins = true
        addSubview(listContentView)
        listContentView.preservesSuperviewLayoutMargins = true
        listContentView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bottomContainer)
        bottomContainer.translatesAutoresizingMaskIntoConstraints = false
        bottomContainer.axis = .vertical
        bottomContainer.spacing = GlobalConstants.listItemMediumMarginVertical
        bottomContainer.addArrangedSubview(slider)
        bottomContainer.addArrangedSubview(captionView)

        NSLayoutConstraint.activate([
            listContentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            listContentView.topAnchor.constraint(equalTo: topAnchor),
            listContentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomContainer.topAnchor.constraint(equalTo: listContentView.bottomAnchor),
            bottomContainer.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            bottomContainer.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
            bottomContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -GlobalConstants.listItemMediumMarginVertical),
        ])
        slider.minimumValue = 0
        slider.maximumValue = 100
        slider.addTarget(self, action: #selector(handleSlideEnd(_:)), for: .touchUpInside)
        slider.addTarget(self, action: #selector(handleSlideEnd(_:)), for: .touchUpOutside)
        slider.addTarget(self, action: #selector(handleSlideEnd(_:)), for: .touchCancel)
    }

    private func apply(configuration: SliderConfiguration) {
        currentConfiguration = configuration
        directionalLayoutMargins = configuration.listContent.directionalLayoutMargins
        listContentView.configuration = configuration.listContent
        var caption = UIListContentConfiguration.celestiaCell()
        caption.directionalLayoutMargins = .zero
        caption.axesPreservingSuperviewLayoutMargins = []
        caption.secondaryText = configuration.caption
        captionView.configuration = caption
        captionView.isHidden = configuration.caption == nil
        slider.value = Float(configuration.value) * 100
    }

    @objc private func handleSlideEnd(_ sender: UISlider) {
        let value = Double(sender.value / 100)
        currentConfiguration.value = value
        currentConfiguration.valueChanged(value)
    }
}
