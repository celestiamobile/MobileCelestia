// SettingsModel.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import CelestiaCore
import CelestiaFoundation
import Foundation
import UIKit

public enum OtherSettingType: Sendable {
    case about
    case lab
    case render
    case time
    case dataLocation
    #if !os(visionOS)
    case frameRate
    case font
    case toolbar
    case notifications
    #if !targetEnvironment(macCatalyst)
    case appIcon
    #endif
    #endif
}

public enum AssociatedItem: Sendable {
    case other(type: OtherSettingType)
    case common(item: AssociatedCommonItem)
    case slider(item: AssociatedSliderItem)
    case checkmark(item: AssociatedCheckmarkItem)
    case keyedSelection(item: AssociatedKeyedSelectionItem)
    case selection(item: AssociatedSelectionSingleItem)
    case prefSelection(item: AssociatedPreferenceSelectionItem)
    case prefSwitch(item: AssociatedPreferenceSwitchItem)
    case prefSlider(item: AssociatedPreferenceSliderItem)
    case prefReset
    case hideLab
    case custom(item: AssociatedCustomItem)
    case action(item: AssociatedActionItem)
}

public struct SettingItem: Sendable {
    public let name: String
    public let subtitle: String?
    public let associatedItem: AssociatedItem
    public let visibilityCondition: SettingVisibilityCondition?

    public init(name: String, subtitle: String? = nil, associatedItem: AssociatedItem, visibilityCondition: SettingVisibilityCondition? = nil) {
        self.name = name
        self.subtitle = subtitle
        self.associatedItem = associatedItem
        self.visibilityCondition = visibilityCondition
    }
}

public indirect enum SettingVisibilityCondition: Sendable {
    case coreInteger(key: String, equals: Int)
    case coreEnabled(key: String)
    case corePositive(key: String)
    case all([SettingVisibilityCondition])
    case any([SettingVisibilityCondition])
}

public struct SettingActionItem: Sendable {
    public let action: Int8

    public init(action: Int8) {
        self.action = action
    }
}

public struct SettingSection: Sendable {
    public let title: String?
    public let items: [SettingItem]

    public init(title: String?, items: [SettingItem]) {
        self.title = title
        self.items = items
    }
}

public struct SettingCommonItem: Sendable {
    public struct Section: Sendable {
        public let header: String?
        public let rows: [SettingItem]
        public let footer: String?

        public init(header: String?, rows: [SettingItem], footer: String?) {
            self.header = header
            self.rows = rows
            self.footer = footer
        }
    }

    public let title: String
    public let sections: [Section]
    public init(title: String, sections: [Section]) {
        self.title = title
        self.sections = sections
    }
}

public extension SettingCommonItem {
    init(title: String, items: [SettingItem]) {
        self.init(title: title, sections: [Section(header: nil, rows: items, footer: nil)])
    }

    init(item: SettingItem) {
        self.init(title: item.name, items: [item])
    }
}

public struct SettingSelectionItem: Sendable {
    public let name: String
    public let index: Int

    public init(name: String, index: Int) {
        self.name = name
        self.index = index
    }
}

public struct SettingKeyedSelectionItem: Sendable {
    public let name: String
    public let key: String
    public let index: Int

    public init(name: String, key: String, index: Int) {
        self.name = name
        self.key = key
        self.index = index
    }
}

public struct SettingSelectionSingleItem: Sendable {
    public struct Option: Sendable {
        public let name: String
        public let value: Int

        public init(name: String, value: Int) {
            self.name = name
            self.value = value
        }
    }

    public let key: String
    public let options: [Option]
    public let defaultOption: Int

    public init(key: String, options: [Option], defaultOption: Int) {
        self.key = key
        self.options = options
        self.defaultOption = defaultOption
    }
}

public struct SettingSliderItem: Sendable {
    public let key: String
    public let minValue: Double
    public let maxValue: Double
    public let isLogarithmic: Bool
    public let step: Double?

    // A logarithmic slider starting at zero reserves its first position for Off.
    private static let stepsPerDecade = 20.0
    private static let lastTick = 1 + 4 * stepsPerDecade

    var hasLogarithmicOff: Bool { isLogarithmic && minValue == 0 }

    func sliderPosition(for value: Double) -> Double {
        if hasLogarithmicOff {
            guard value > 0 else { return 0 }
            let tick = Self.lastTick + Self.stepsPerDecade * log10(min(value, maxValue) / maxValue)
            return max(1, tick) / Self.lastTick
        }
        if isLogarithmic {
            let clamped = max(minValue, min(maxValue, value))
            return (log(clamped) - log(minValue)) / (log(maxValue) - log(minValue))
        }
        return (value - minValue) / (maxValue - minValue)
    }

    func value(at position: Double) -> Double {
        if hasLogarithmicOff {
            let tick = (position * Self.lastTick).rounded()
            return tick == 0 ? 0 : maxValue * pow(10, (tick - Self.lastTick) / Self.stepsPerDecade)
        }
        if isLogarithmic {
            return exp(log(minValue) + position * (log(maxValue) - log(minValue)))
        }
        let offset = position * (maxValue - minValue)
        if let step {
            return (offset / step).rounded() * step + minValue
        }
        return offset + minValue
    }

    public init(key: String, minValue: Double, maxValue: Double, isLogarithmic: Bool = false, step: Double? = nil) {
        self.key = key
        self.minValue = minValue
        self.maxValue = maxValue
        self.isLogarithmic = isLogarithmic
        self.step = step
    }
}

public enum TextItem {
    case short(title: String, detail: String?)
    case action(title: String)
    case long(content: String)
    case link(title: String, url: URL, localizable: Bool)
}

public struct SettingCheckmarkItem: Sendable {
    public enum Representation: Sendable {
        case checkmark
        case `switch`
    }

    public let name: String
    public let key: String
    public let representation: Representation

    public init(name: String, key: String, representation: Representation) {
        self.name = name
        self.key = key
        self.representation = representation
    }

    public init(name: String, key: String) {
        self.init(name: name, key: key, representation: .checkmark)
    }
}

public extension Array where Element == SettingCheckmarkItem {
    func toSection(header: String? = nil, footer: String? = nil) -> SettingCommonItem.Section {
        return SettingCommonItem.Section(
            header: header,
            rows: map({ item in
                return SettingItem(
                    name: item.name,
                    associatedItem: .checkmark(item: item)
                )
            }),
            footer: footer
        )
    }
}

public struct AssociatedSelectionItem: Sendable {
    public let key: String
    public let subtitle: String?
    public let items: [SettingSelectionItem]

    public func toSection(header: String? = nil, footer: String? = nil) -> SettingCommonItem.Section {
        return SettingCommonItem.Section(header: header, rows: items.map { item in
            return SettingItem(
                name: item.name,
                subtitle: subtitle,
                associatedItem: .keyedSelection(item: SettingKeyedSelectionItem(name: item.name, key: key, index: item.index))
            )
        }, footer: footer)
    }

    public init(key: String, subtitle: String? = nil, items: [SettingSelectionItem]) {
        self.key = key
        self.subtitle = subtitle
        self.items = items
    }
}

public struct SettingPreferenceSwitchItem: Sendable {
    public let key: UserDefaultsKey
    public let defaultOn: Bool

    public init(key: UserDefaultsKey, defaultOn: Bool) {
        self.key = key
        self.defaultOn = defaultOn
    }
}

public struct SettingPreferenceSelectionItem: Sendable {
    public struct Option: Sendable {
        public let name: String
        public let value: Int

        public init(name: String, value: Int) {
            self.name = name
            self.value = value
        }
    }

    public let key: UserDefaultsKey
    public let options: [Option]
    public let defaultOption: Int

    public init(key: UserDefaultsKey, options: [Option], defaultOption: Int) {
        self.key = key
        self.options = options
        self.defaultOption = defaultOption
    }
}

public struct SettingPreferenceSliderItem: Sendable {
    public let key: UserDefaultsKey
    public let minValue: Double
    public let maxValue: Double
    public let defaultValue: Double

    public init(key: UserDefaultsKey, minValue: Double, maxValue: Double, defaultValue: Double) {
        self.key = key
        self.minValue = minValue
        self.maxValue = maxValue
        self.defaultValue = defaultValue
    }
}

public final class BlockHolder<T: Sendable>: NSObject, Sendable {
    public let block: @Sendable (T) -> Void

    public init(block: @escaping @Sendable (T) -> Void) {
        self.block = block
        super.init()
    }
}

public typealias AssociatedCommonItem = SettingCommonItem
public typealias AssociatedSliderItem = SettingSliderItem
public typealias AssociatedActionItem = SettingActionItem
public typealias AssociatedCheckmarkItem = SettingCheckmarkItem
public typealias AssociatedKeyedSelectionItem = SettingKeyedSelectionItem
public typealias AssociatedSelectionSingleItem = SettingSelectionSingleItem
public typealias AssociatedPreferenceSwitchItem = SettingPreferenceSwitchItem
public typealias AssociatedPreferenceSelectionItem = SettingPreferenceSelectionItem
public typealias AssociatedPreferenceSliderItem = SettingPreferenceSliderItem
public typealias AssociatedCustomItem = BlockHolder<AppCore>

public func displaySettings() -> SettingSection {
    return SettingSection(
        title: CelestiaString("Display", comment: "Display settings"),
        items: [
            SettingItem(
                name: CelestiaString("Objects", comment: ""),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Objects", comment: ""),
                        sections: [
                            [
                                SettingCheckmarkItem(name: CelestiaString("Stars", comment: "Tab for stars in Star Browser"), key: "showStars"),
                                SettingCheckmarkItem(name: CelestiaString("Planets", comment: ""), key: "showPlanets"),
                                SettingCheckmarkItem(name: CelestiaString("Dwarf Planets", comment: ""), key: "showDwarfPlanets"),
                                SettingCheckmarkItem(name: CelestiaString("Moons", comment: ""), key: "showMoons"),
                                SettingCheckmarkItem(name: CelestiaString("Minor Moons", comment: ""), key: "showMinorMoons"),
                                SettingCheckmarkItem(name: CelestiaString("Asteroids", comment: ""), key: "showAsteroids"),
                                SettingCheckmarkItem(name: CelestiaString("Comets", comment: ""), key: "showComets"),
                                SettingCheckmarkItem(name: CelestiaString("Spacecraft", comment: "Plural"), key: "showSpacecrafts"),
                                SettingCheckmarkItem(name: CelestiaString("Galaxies", comment: ""), key: "showGalaxies"),
                                SettingCheckmarkItem(name: CelestiaString("Nebulae", comment: ""), key: "showNebulae"),
                                SettingCheckmarkItem(name: CelestiaString("Globulars", comment: ""), key: "showGlobulars"),
                                SettingCheckmarkItem(name: CelestiaString("Open Clusters", comment: ""), key: "showOpenClusters"),
                            ].toSection()
                        ]
                    )
                )
            ),
            SettingItem(
                name: CelestiaString("Features", comment: ""),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Features", comment: ""),
                        sections: [
                            [
                                SettingCheckmarkItem(name: CelestiaString("Atmospheres", comment: ""), key: "showAtmospheres"),
                                SettingCheckmarkItem(name: CelestiaString("Clouds", comment: ""), key: "showCloudMaps"),
                                SettingCheckmarkItem(name: CelestiaString("Cloud Shadows", comment: ""), key: "showCloudShadows"),
                                SettingCheckmarkItem(name: CelestiaString("Night Lights", comment: ""), key: "showNightMaps"),
                                SettingCheckmarkItem(name: CelestiaString("Planet Rings", comment: ""), key: "showPlanetRings"),
                                SettingCheckmarkItem(name: CelestiaString("Ring Shadows", comment: ""), key: "showRingShadows"),
                                SettingCheckmarkItem(name: CelestiaString("Comet Tails", comment: ""), key: "showCometTails"),
                                SettingCheckmarkItem(name: CelestiaString("Eclipse Shadows", comment: ""), key: "showEclipseShadows"),
                            ].toSection()
                        ]
                    )
                )
            ),
            SettingItem(
                name: CelestiaString("Orbits", comment: ""),
                associatedItem: .common(item:
                    AssociatedCommonItem(title: CelestiaString("Orbits", comment: ""), sections: [
                        .init(
                            header: nil,
                            rows: [
                            SettingItem(
                                name: CelestiaString("Show Orbits", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Show Orbits", comment: ""), key: "showOrbits", representation: .switch)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Fading Orbits", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Fading Orbits", comment: ""), key: "showFadingOrbits", representation: .switch)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Partial Trajectories", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Partial Trajectories", comment: ""), key: "showPartialTrajectories", representation: .switch)
                                )
                            ),
                        ], footer: nil),
                        .init(
                            header: nil,
                            rows: [
                            SettingItem(
                                name: CelestiaString("Stars", comment: "Tab for stars in Star Browser"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Stars", comment: "Tab for stars in Star Browser"), key: "showStellarOrbits", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Planets", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Planets", comment: ""), key: "showPlanetOrbits", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Dwarf Planets", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Dwarf Planets", comment: ""), key: "showDwarfPlanetOrbits", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Moons", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Moons", comment: ""), key: "showMoonOrbits", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Minor Moons", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Minor Moons", comment: ""), key: "showMinorMoonOrbits", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Asteroids", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Asteroids", comment: ""), key: "showAsteroidOrbits", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Comets", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Comets", comment: ""), key: "showCometOrbits", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Spacecraft", comment: "Plural"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Spacecraft", comment: "Plural"), key: "showSpacecraftOrbits", representation: .checkmark)
                                )
                            ),
                        ], footer: nil),
                    ])
                )
            ),
            SettingItem(
                name: CelestiaString("Grids", comment: ""),
                associatedItem: .common(item:
                    AssociatedCommonItem(title: CelestiaString("Grids", comment: ""), sections: [
                        .init(
                            header: nil,
                            rows: [
                            SettingItem(
                                name: CelestiaString("Equatorial", comment: "Grids"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Equatorial", comment: "Grids"), key: "showCelestialSphere", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Ecliptic", comment: "Grids"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Ecliptic", comment: "Grids"), key: "showEclipticGrid", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Horizontal", comment: "Grids"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Horizontal", comment: "Grids"), key: "showHorizonGrid", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Galactic", comment: "Grids"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Galactic", comment: "Grids"), key: "showGalacticGrid", representation: .checkmark)
                                )
                            ),
                        ], footer: nil),
                        .init(
                            header: nil,
                            rows: [
                            SettingItem(
                                name: CelestiaString("Ecliptic Line", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Ecliptic Line", comment: ""), key: "showEcliptic", representation: .checkmark)
                                )
                            ),
                        ], footer: nil)
                    ])
                )
            ),
            SettingItem(
                name: CelestiaString("Constellations", comment: ""),
                associatedItem: .common(item:
                    AssociatedCommonItem(title: CelestiaString("Constellations", comment: ""), items: [
                        SettingItem(
                            name: CelestiaString("Show Diagrams", comment: "Show constellation diagrams"),
                            associatedItem: .checkmark(item:
                                SettingCheckmarkItem(name: CelestiaString("Show Diagrams", comment: "Show constellation diagrams"), key: "showDiagrams", representation: .checkmark)
                            )
                        ),
                        SettingItem(
                            name: CelestiaString("Show Labels", comment: "Constellation labels"),
                            associatedItem: .checkmark(item:
                                SettingCheckmarkItem(name: CelestiaString("Show Labels", comment: "Constellation labels"), key: "showConstellationLabels", representation: .checkmark)
                            )
                        ),
                        SettingItem(
                            name: CelestiaString("Show Labels in Latin", comment: "Constellation labels in Latin"),
                            associatedItem: .checkmark(item:
                                SettingCheckmarkItem(name: CelestiaString("Show Labels in Latin", comment: "Constellation labels in Latin"), key: "showLatinConstellationLabels", representation: .checkmark)
                            )
                        ),
                        SettingItem(
                            name: CelestiaString("Show Boundaries", comment: "Show constellation boundaries"),
                            associatedItem: .checkmark(item:
                                SettingCheckmarkItem(name: CelestiaString("Show Boundaries", comment: "Show constellation boundaries"), key: "showBoundaries", representation: .checkmark)
                            )
                        ),
                    ])
                )
            ),
            SettingItem(
                name: CelestiaString("Labels", comment: "Labels to display"),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Labels", comment: "Labels to display"),
                        sections: [
                            [
                                SettingCheckmarkItem(name: CelestiaString("Stars", comment: "Tab for stars in Star Browser"), key: "showStarLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Planets", comment: ""), key: "showPlanetLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Dwarf Planets", comment: ""), key: "showDwarfPlanetLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Moons", comment: ""), key: "showMoonLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Minor Moons", comment: ""), key: "showMinorMoonLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Asteroids", comment: ""), key: "showAsteroidLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Comets", comment: ""), key: "showCometLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Spacecraft", comment: "Plural"), key: "showSpacecraftLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Galaxies", comment: ""), key: "showGalaxyLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Nebulae", comment: ""), key: "showNebulaLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Globulars", comment: ""), key: "showGlobularLabels"),
                                SettingCheckmarkItem(name: CelestiaString("Open Clusters", comment: ""), key: "showOpenClusterLabels"),
                            ].toSection(),
                            .init(
                                header: CelestiaString("Locations", comment: "Location labels to display"),
                                rows: [
                            SettingItem(
                                name: CelestiaString("Show Locations", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Show Locations", comment: ""), key: "showLocationLabels", representation: .switch)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Minimum Labeled Feature Size", comment: "Minimum feature size that we should display a label for"),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "minimumFeatureSize", minValue: 0, maxValue: 99)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Cities", comment: ""),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Cities", comment: ""), key: "showCityLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Observatories", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Observatories", comment: "Location labels"), key: "showObservatoryLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Landing Sites", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Landing Sites", comment: "Location labels"), key: "showLandingSiteLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Craters", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Craters", comment: "Location labels"), key: "showCraterLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Valles (Valleys)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Valles (Valleys)", comment: "Location labels"), key: "showVallisLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Montes (Mountains)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Montes (Mountains)", comment: "Location labels"), key: "showMonsLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Plana (Plateaus)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Plana (Plateaus)", comment: "Location labels"), key: "showPlanumLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Chasmata (Canyons)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Chasmata (Canyons)", comment: "Location labels"), key: "showChasmaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Paterae (Irregular Craters)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Paterae (Irregular Craters)", comment: "Location labels"), key: "showPateraLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Maria (Seas)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Maria (Seas)", comment: "Location labels"), key: "showMareLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Rupes (Scarps)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Rupes (Scarps)", comment: "Location labels"), key: "showRupesLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Tesserae (Tile-like Terrain)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Tesserae (Tile-like Terrain)", comment: "Location labels"), key: "showTesseraLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Regiones (Regions)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Regiones (Regions)", comment: "Location labels"), key: "showRegioLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Chaos (Chaotic Terrain)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Chaos (Chaotic Terrain)", comment: "Location labels"), key: "showChaosLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Terrae (Land Masses)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Terrae (Land Masses)", comment: "Location labels"), key: "showTerraLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Astra (Radial Features)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Astra (Radial Features)", comment: "Location labels"), key: "showAstrumLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Coronae (Oval Features)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Coronae (Oval Features)", comment: "Location labels"), key: "showCoronaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Dorsa (Ridges)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Dorsa (Ridges)", comment: "Location labels"), key: "showDorsumLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Fossae (Long Depressions)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Fossae (Long Depressions)", comment: "Location labels"), key: "showFossaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Catenae (Crater Chains)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Catenae (Crater Chains)", comment: "Location labels"), key: "showCatenaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Mensae (Flat-Topped Hills)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Mensae (Flat-Topped Hills)", comment: "Location labels"), key: "showMensaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Rimae (Fissures)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Rimae (Fissures)", comment: "Location labels"), key: "showRimaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Undae (Dunes)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Undae (Dunes)", comment: "Location labels"), key: "showUndaeLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Tholi (Small Domes)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Tholi (Small Domes)", comment: "Location labels"), key: "showTholusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Reticula (Reticular Patterns)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Reticula (Reticular Patterns)", comment: "Location labels"), key: "showReticulumLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Planitiae (Plains)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Planitiae (Plains)", comment: "Location labels"), key: "showPlanitiaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Lineae (Elongate Markings)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Lineae (Elongate Markings)", comment: "Location labels"), key: "showLineaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Fluctus (Flow Terrain)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Fluctus (Flow Terrain)", comment: "Location labels"), key: "showFluctusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Farra (Pancake-like Structures)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Farra (Pancake-like Structures)", comment: "Location labels"), key: "showFarrumLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Volcanoes", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Volcanoes", comment: "Location labels"), key: "showEruptiveCenterLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Insulae (Islands)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Insulae (Islands)", comment: "Location labels"), key: "showInsulaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Albedo Features", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Albedo Features", comment: "Location labels"), key: "showAlbedoLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Arcus (Arc-Shaped Features)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Arcus (Arc-Shaped Features)", comment: "Location labels"), key: "showArcusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Cavi (Hollows)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Cavi (Hollows)", comment: "Location labels"), key: "showCavusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Colles (Small Hills)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Colles (Small Hills)", comment: "Location labels"), key: "showCollesLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Faculae (Bright Spots)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Faculae (Bright Spots)", comment: "Location labels"), key: "showFaculaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Flexus (Cuspate Features)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Flexus (Cuspate Features)", comment: "Location labels"), key: "showFlexusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Flumina (Channels)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Flumina (Channels)", comment: "Location labels"), key: "showFlumenLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Freta (Straits)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Freta (Straits)", comment: "Location labels"), key: "showFretumLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Labes (Landslides)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Labes (Landslides)", comment: "Location labels"), key: "showLabesLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Labyrinthi (Valley Complexes)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Labyrinthi (Valley Complexes)", comment: "Location labels"), key: "showLabyrinthusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Lacunae (Irregular Depressions)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Lacunae (Irregular Depressions)", comment: "Location labels"), key: "showLacunaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Lacus (Lakes)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Lacus (Lakes)", comment: "Location labels"), key: "showLacusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Large Ringed Features", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Large Ringed Features", comment: "Location labels"), key: "showLargeRingedLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Lobi (Lobate Features)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Lobi (Lobate Features)", comment: "Location labels"), key: "showLobusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Lingulae (Tongue-Shaped Features)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Lingulae (Tongue-Shaped Features)", comment: "Location labels"), key: "showLingulaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Maculae (Dark Spots)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Maculae (Dark Spots)", comment: "Location labels"), key: "showMaculaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Oceani (Oceans)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Oceani (Oceans)", comment: "Location labels"), key: "showOceanusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Paludes (Swamps)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Paludes (Swamps)", comment: "Location labels"), key: "showPalusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Plumes", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Plumes", comment: "Location labels"), key: "showPlumeLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Promontoria (Capes)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Promontoria (Capes)", comment: "Location labels"), key: "showPromontoriumLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Satellite Features", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Satellite Features", comment: "Location labels"), key: "showSatelliteLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Scopuli (Irregular Scarps)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Scopuli (Irregular Scarps)", comment: "Location labels"), key: "showScopulusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Serpentes (Serpentine Features)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Serpentes (Serpentine Features)", comment: "Location labels"), key: "showSerpensLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Sinus (Bays)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Sinus (Bays)", comment: "Location labels"), key: "showSinusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Sulci (Parallel Grooves)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Sulci (Parallel Grooves)", comment: "Location labels"), key: "showSulcusLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Vastitates (Widespread Lowlands)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Vastitates (Widespread Lowlands)", comment: "Location labels"), key: "showVastitasLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Virgae (Streaks)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Virgae (Streaks)", comment: "Location labels"), key: "showVirgaLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Saxa (Boulders)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Saxa (Boulders)", comment: "Location labels"), key: "showSaxumLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Colla (Necks)", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Colla (Necks)", comment: "Location labels"), key: "showCollumLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Cosmodromes", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Cosmodromes", comment: "Location labels"), key: "showCosmodromeLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Rings", comment: "Location labels"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Rings", comment: "Location labels"), key: "showRingLabels", representation: .checkmark)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Other", comment: "Other location labels; Android/iOS, Other objects to choose from in Eclipse Finder"),
                                associatedItem: .checkmark(item:
                                    SettingCheckmarkItem(name: CelestiaString("Other", comment: "Other location labels; Android/iOS, Other objects to choose from in Eclipse Finder"), key: "showOtherLabels", representation: .checkmark)
                                )
                            ),
                        ], footer: nil)
                        ]
                    )
                )
            ),
            SettingItem(
                name: CelestiaString("Markers", comment: ""),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Markers", comment: ""),
                        sections: [
                            .init(
                                header: nil,
                                rows: [
                                SettingItem(
                                    name: CelestiaString("Show Markers", comment: ""),
                                    associatedItem: .checkmark(item:
                                        SettingCheckmarkItem(name: CelestiaString("Show Markers", comment: ""), key: "showMarkers", representation: .switch)
                                    )
                                ),
                                SettingItem(
                                    name: CelestiaString("Unmark All", comment: "Unmark all objects"),
                                    associatedItem: .custom(item:
                                        AssociatedCustomItem { core in
                                            core.simulation.universe.unmarkAll()
                                        }
                                    )
                                )
                            ], footer: nil)
                        ]
                    )
                )
            ),
            SettingItem(
                name: CelestiaString("Reference Vectors", comment: "Reference vectors for an object"),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Reference Vectors", comment: "Reference vectors for an object"),
                        sections: [
                            .init(header: nil, rows: [
                                AssociatedCheckmarkItem(name: CelestiaString("Show Body Axes", comment: "Reference vector"), key: "showBodyAxes"),
                                AssociatedCheckmarkItem(name: CelestiaString("Show Frame Axes", comment: "Reference vector"), key: "showFrameAxes"),
                                AssociatedCheckmarkItem(name: CelestiaString("Show Sun Direction", comment: "Reference vector"), key: "showSunDirection"),
                                AssociatedCheckmarkItem(name: CelestiaString("Show Velocity Vector", comment: "Reference vector"), key: "showVelocityVector"),
                                AssociatedCheckmarkItem(name: CelestiaString("Show Planetographic Grid", comment: "Reference vector"), key: "showPlanetographicGrid"),
                                AssociatedCheckmarkItem(name: CelestiaString("Show Terminator", comment: "Reference vector"), key: "showTerminator"),
                            ].map { (item) -> SettingItem in
                                return .init(name: item.name, associatedItem: .checkmark(item: item))
                            }, footer: CelestiaString("Reference vectors are only visible for the current selected solar system object.", comment: ""))
                        ]
                    )
                )
            )
        ])
}

#if !os(visionOS)
public func timeAndRegionSettings() -> SettingSection {
    return SettingSection(
        title: CelestiaString("Time & Region", comment: "time and region related settings"),
        items: [
            SettingItem(
                name: CelestiaString("Time Zone", comment: ""),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Time Zone", comment: ""),
                        sections: [
                            AssociatedSelectionItem(
                                key: "timeZone",
                                items: [
                                    SettingSelectionItem(name: CelestiaString("Local Time", comment: ""), index: 0),
                                    SettingSelectionItem(name: CelestiaString("UTC", comment: ""), index: 1),
                                ]
                            ).toSection()
                        ]
                    )
                )
            ),
            SettingItem(
                name: CelestiaString("Date Format", comment: ""),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Date Format", comment: ""),
                        sections: [
                            AssociatedSelectionItem(
                                key: "dateFormat",
                                items: [
                                    SettingSelectionItem(name: CelestiaString("Default", comment: ""), index: 0),
                                    SettingSelectionItem(name: CelestiaString("YYYY MMM DD HH:MM:SS TZ", comment: ""), index: 1),
                                    SettingSelectionItem(name: CelestiaString("UTC Offset", comment: ""), index: 2),
                                    SettingSelectionItem(name: CelestiaString("ISO 8601", comment: ""), index: 3),
                                ]
                            ).toSection()
                        ]
                    )
                )
            ),
            SettingItem(name: CelestiaString("Current Time", comment: ""), associatedItem: .other(type: .time)),
            SettingItem(
                name: CelestiaString("Measure Units", comment: "Measurement system"),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Measure Units", comment: "Measurement system"),
                        sections: [
                            AssociatedSelectionItem(
                                key: "measurementSystem",
                                items: [
                                    SettingSelectionItem(name: CelestiaString("Metric", comment: "Metric measurement system"), index: 0),
                                    SettingSelectionItem(name: CelestiaString("Imperial", comment: "Imperial measurement system"), index: 1),
                                ]
                            ).toSection(),
                            AssociatedSelectionItem(
                                key: "temperatureScale",
                                items: [
                                    SettingSelectionItem(name: CelestiaString("Kelvin", comment: "Temperature scale"), index: 0),
                                    SettingSelectionItem(name: CelestiaString("Celsius", comment: "Temperature scale"), index: 1),
                                    SettingSelectionItem(name: CelestiaString("Fahrenheit", comment: "Temperature scale"), index: 2),
                                ]
                            ).toSection(header: CelestiaString("Temperature Scale", comment: ""))
                        ]
                    )
                )
            ),
            SettingItem(
                name: CelestiaString("Info Display", comment: "HUD display"),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Info Display", comment: "HUD display"),
                        sections: [
                            AssociatedSelectionItem(
                                key: "hudDetail",
                                items: [
                                    SettingSelectionItem(name: CelestiaString("None", comment: "Empty HUD display"), index: 0),
                                    SettingSelectionItem(name: CelestiaString("Terse", comment: "Terse HUD display"), index: 1),
                                    SettingSelectionItem(name: CelestiaString("Verbose", comment: "Verbose HUD display"), index: 2),
                                ]
                            ).toSection()
                        ]
                    )
                )
            ),
        ])
}
#endif

public func rendererSettings(extraItems: [SettingItem]) -> SettingSection {
    var items: [SettingItem] = [
        SettingItem(
            name: CelestiaString("Stars", comment: "Star rendering settings"),
            associatedItem: .common(item:
                AssociatedCommonItem(
                    title: CelestiaString("Stars", comment: "Star rendering settings"),
                    sections: [
                        .init(header: nil, rows: [
                            SettingItem(name: CelestiaString("Star Style", comment: ""), associatedItem: .selection(item: 
                                AssociatedSelectionSingleItem(key: "starStyle", options: [
                                    .init(name: CelestiaString("Fuzzy Points", comment: "Star style"), value: 0),
                                    .init(name: CelestiaString("Points", comment: "Star style"), value: 1),
                                    .init(name: CelestiaString("Scaled Discs", comment: "Star style"), value: 2),
                                    .init(name: CelestiaString("Point Spread Function", comment: "Star style"), value: 3),
                                ], defaultOption: 0)
                            )),
                            SettingItem(
                                name: CelestiaString("Point Radius", comment: "PSF star setting"),
                                subtitle: CelestiaString("Pixel radius of a unit-irradiance star sprite.", comment: "PSF star setting footnote"),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "starPointRadius", minValue: 1, maxValue: 10)
                                ),
                                visibilityCondition: .coreInteger(key: "starStyle", equals: 3)
                            ),
                            SettingItem(
                                name: CelestiaString("Bloom Compactness", comment: "PSF star setting"),
                                subtitle: CelestiaString("Extent of the eye PSF glow around bright stars. Lower values widen the glow at higher GPU cost.", comment: "PSF star setting footnote"),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "starOptimization", minValue: 0.05, maxValue: 1)
                                ),
                                visibilityCondition: .coreInteger(key: "starStyle", equals: 3)
                            ),
                            SettingItem(
                                name: CelestiaString("Max Irradiance", comment: "PSF star setting"),
                                subtitle: CelestiaString("Soft upper limit on per-star peak irradiance to prevent bloom saturation.", comment: "PSF star setting footnote"),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "starMaxIrradiance", minValue: 1, maxValue: 1000000, isLogarithmic: true)
                                ),
                                visibilityCondition: .coreInteger(key: "starStyle", equals: 3)
                            ),
                            SettingItem(
                                name: CelestiaString("Dim Clip Factor", comment: "PSF star setting"),
                                subtitle: CelestiaString("Soft-clips dim stars below this multiple of the perceptual visibility floor.", comment: "PSF star setting footnote"),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "starDimClipFactor", minValue: 1, maxValue: 100)
                                ),
                                visibilityCondition: .coreInteger(key: "starStyle", equals: 3)
                            ),
                            SettingItem(
                                name: CelestiaString("Exposure", comment: "PSF star setting"),
                                subtitle: CelestiaString("Brightness multiplier applied to every star, extending the visible magnitude limit.", comment: "PSF star setting footnote"),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "starExposure", minValue: 0.01, maxValue: 1000000, isLogarithmic: true)
                                ),
                                visibilityCondition: .all([
                                    .coreInteger(key: "starStyle", equals: 3),
                                    .coreInteger(key: "exposureMode", equals: 0),
                                ])
                            ),
                        ], footer: nil),
                        .init(header: nil, rows: [
                            SettingItem(name: CelestiaString("Star Colors", comment: ""), associatedItem: .selection(item:
                                AssociatedSelectionSingleItem(key: "starColors", options: [
                                    .init(name: CelestiaString("Classic Colors", comment: "Star colors option"), value: 0),
                                    .init(name: CelestiaString("Blackbody Illuminant E", comment: "Star colors option"), value: 1),
                                    .init(name: CelestiaString("Blackbody D65", comment: "Star colors option"), value: 2),
                                    .init(name: CelestiaString("Blackbody (Solar Whitepoint)", comment: "Star colors option"), value: 3),
                                    .init(name: CelestiaString("Blackbody (Vega Whitepoint)", comment: "Star colors option"), value: 4),
                                ], defaultOption: 2)
                            )),
                            SettingItem(
                                name: CelestiaString("Tinted Illumination Saturation", comment: ""),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "tintSaturation", minValue: 0, maxValue: 1)
                                )
                            ),
                        ], footer: CelestiaString("Tinted illumination saturation setting is only effective with Blackbody star colors.", comment: "")),
                        .init(header: nil, rows: [
                            SettingItem(
                                name: CelestiaString("Auto Mag", comment: "Auto mag for star display"),
                                associatedItem: .checkmark(item:
                                    AssociatedCheckmarkItem(name: CelestiaString("Auto Mag", comment: "Auto mag for star display"), key: "showAutoMag", representation: .switch)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Faintest Stars", comment: "Control the faintest star that Celestia should display"),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "faintestVisible", minValue: 3, maxValue: 12)
                                )
                            ),
                        ], footer: nil),
                    ]
                )
            )
        ),
        SettingItem(
            name: CelestiaString("Rendering", comment: "Rendering settings"),
            associatedItem: .common(item:
                AssociatedCommonItem(
                    title: CelestiaString("Rendering", comment: "Rendering settings"),
                    sections: [
                        .init(header: nil, rows: [
                            SettingItem(
                                name: CelestiaString("Smooth Lines", comment: "Smooth lines for rendering"),
                                associatedItem: .checkmark(item:
                                    AssociatedCheckmarkItem(name: CelestiaString("Smooth Lines", comment: "Smooth lines for rendering"), key: "showSmoothLines", representation: .switch)
                                )
                            ),
                        ], footer: nil),
                        .init(header: nil, rows: [
                            SettingItem(
                                name: CelestiaString("Ambient Light", comment: "In setting"),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "ambientLightLevel", minValue: 0, maxValue: 1)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Galaxy Brightness", comment: "Render parameter"),
                                associatedItem: .slider(item:
                                    AssociatedSliderItem(key: "galaxyBrightness", minValue: 0, maxValue: 1)
                                )
                            ),
                        ], footer: nil),
                    ]
                )
            )
        ),
    ]
    #if !os(visionOS)
    items.append(SettingItem(name: CelestiaString("Frame Rate", comment: "Frame rate of simulation"), associatedItem: .other(type: .frameRate)))
    #endif
    items.append(contentsOf: extraItems)
    items.append(SettingItem(name: CelestiaString("Render Info", comment: "Information about renderer"), associatedItem: .other(type: .render)))

    return SettingSection(title: CelestiaString("Renderer", comment: "In settings"), items: items)
}

public func textureResolutionSetting() -> SettingItem {
    SettingItem(
        name: CelestiaString("Texture Resolution", comment: ""),
        associatedItem: .selection(
            item: AssociatedSelectionSingleItem(
                key: "resolution",
                options: [
                    .init(name: CelestiaString("Low", comment: "Low resolution"), value: 0),
                    .init(name: CelestiaString("Medium", comment: "Medium resolution"), value: 1),
                    .init(name: CelestiaString("High", comment: "High resolution"), value: 2),
                ],
                defaultOption: 1
            )
        )
    )
}

private let shadowMapSizeFormatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = 0
    return formatter
}()

private let shadowMapSizeOptions: [AssociatedPreferenceSelectionItem.Option] = [0, 1024, 2048, 4096, 8192].map { size in
    .init(name: shadowMapSizeFormatter.string(from: size), value: size)
}

private let segmentCountOptions: [AssociatedSelectionSingleItem.Option] = (1...16).map { count in
    .init(name: String(count), value: count)
}

public func rendererQualitySetting(displayItems: [SettingItem]) -> SettingItem {
    var sections: [AssociatedCommonItem.Section] = [
        .init(
            header: CelestiaString("Textures", comment: "Texture rendering quality settings"),
            rows: [textureResolutionSetting()],
            footer: nil
        ),
    ]
    sections.append(.init(
        header: CelestiaString("Shadows", comment: "Shadow rendering quality settings"),
        rows: [
            SettingItem(
                name: CelestiaString("Shadow Resolution", comment: "Resolution of shadow maps"),
                subtitle: CelestiaString("A value of 0 disables self-shadowing. Higher values produce sharper shadows at a greater performance cost.", comment: "Shadow resolution setting footnote"),
                associatedItem: .prefSelection(
                    item: AssociatedPreferenceSelectionItem(key: .shadowMapSize, options: shadowMapSizeOptions, defaultOption: 0)
                )
            ),
        ],
        footer: CelestiaString("Shadow resolution changes take effect after a restart.", comment: "Change requires a restart")
    ))
    sections.append([
        SettingCheckmarkItem(name: CelestiaString("Scene anti-aliasing", comment: "Anti-aliasing for the rendered scene"), key: "sceneMSAA", representation: .switch),
    ].toSection(header: CelestiaString("Display", comment: "Display quality settings")))
    sections.append(.init(
        header: nil,
        rows: displayItems,
        footer: CelestiaString("Configuration will take effect after a restart.", comment: "Change requires a restart")
    ))
    sections.append(.init(
        header: CelestiaString("Atmosphere", comment: "Atmosphere rendering quality settings"),
        rows: [
            SettingItem(
                name: CelestiaString("Atmosphere Segment Count", comment: "Atmosphere rendering quality setting"),
                subtitle: CelestiaString("Number of segments used to integrate atmospheric scattering. Higher values improve quality at a greater performance cost.", comment: "Atmosphere segment count setting description"),
                associatedItem: .selection(
                    item: AssociatedSelectionSingleItem(key: "atmosphereSegmentCount", options: segmentCountOptions, defaultOption: 3)
                )
            ),
            SettingItem(
                name: CelestiaString("Cloud Segment Count", comment: "Cloud rendering quality setting"),
                subtitle: CelestiaString("Number of segments used to render clouds. Higher values improve quality at a greater performance cost.", comment: "Cloud segment count setting description"),
                associatedItem: .selection(
                    item: AssociatedSelectionSingleItem(key: "cloudSegmentCount", options: segmentCountOptions, defaultOption: 2)
                )
            ),
        ],
        footer: nil
    ))
    return SettingItem(
        name: CelestiaString("Quality", comment: "Rendering quality settings"),
        associatedItem: .common(
            item: AssociatedCommonItem(
                title: CelestiaString("Quality", comment: "Rendering quality settings"),
                sections: sections
            )
        )
    )
}

#if !os(visionOS)
@MainActor
public func celestiaPlusSettings() -> SettingSection {
    var items = [
        SettingItem(name: CelestiaString("Font", comment: ""),  associatedItem: .other(type: .font)),
    ]
    #if !targetEnvironment(macCatalyst)
    items.insert(SettingItem(name: CelestiaString("Toolbar", comment: "Toolbar customization entry in Settings"), associatedItem: .other(type: .toolbar)), at: 0)
    if UIApplication.shared.supportsAlternateIcons {
        items.append(SettingItem(name: CelestiaString("App Icon", comment: "App icon customization entry in Settings"), associatedItem: .other(type: .appIcon)))
    }
    #endif
    return SettingSection(title: CelestiaString("Celestia PLUS", comment: "Name for the subscription service"), items: items)
}
#endif

private let gamepadActions = GameControllerAction.allCases
    .filter { $0 != .defaultAction }
    .map { action in
        SettingPreferenceSelectionItem.Option(name: action.name, value: action.rawValue)
    }

private let gamepadActionsWithDefault = [
    SettingPreferenceSelectionItem.Option(name: GameControllerAction.defaultAction.name, value: GameControllerAction.defaultAction.rawValue)
] + gamepadActions

public let gameControllerItem = SettingItem(
    name: CelestiaString("Game Controller", comment: "Settings for game controller"),
    associatedItem: .common(item:
        AssociatedCommonItem(
            title: CelestiaString("Game Controller", comment: "Settings for game controller"),
            sections: [
                .init(header: CelestiaString("Buttons", comment: "Settings for game controller buttons"), rows: [
                    SettingItem(
                        name: CelestiaString("A / X", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapA, options: gamepadActions, defaultOption: GameControllerAction.moveSlower.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("B / Circle", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapB, options: gamepadActionsWithDefault, defaultOption: GameControllerAction.defaultAction.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("X / Square", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapX, options: gamepadActions, defaultOption: GameControllerAction.moveFaster.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("Y / Triangle", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapY, options: gamepadActionsWithDefault, defaultOption: GameControllerAction.defaultAction.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("LB / L1", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapLB, options: gamepadActionsWithDefault, defaultOption: GameControllerAction.defaultAction.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("LT / L2", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapLT, options: gamepadActions, defaultOption: GameControllerAction.rollLeft.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("LS / L3", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapL3, options: gamepadActionsWithDefault, defaultOption: GameControllerAction.defaultAction.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("RB / R1", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapRB, options: gamepadActionsWithDefault, defaultOption: GameControllerAction.defaultAction.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("RT / R2", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapRT, options: gamepadActions, defaultOption: GameControllerAction.rollRight.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("RS / R3", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapR3, options: gamepadActionsWithDefault, defaultOption: GameControllerAction.defaultAction.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("D-pad Up", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapDpadUp, options: gamepadActions, defaultOption: GameControllerAction.pitchUp.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("D-pad Down", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapDpadDown, options: gamepadActions, defaultOption: GameControllerAction.pitchDown.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("D-pad Left", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapDpadLeft, options: gamepadActions, defaultOption: GameControllerAction.rollLeft.rawValue)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("D-pad Right", comment: "Game controller button"),
                        associatedItem: .prefSelection(item:
                            AssociatedPreferenceSelectionItem(key: .gameControllerRemapDpadRight, options: gamepadActions, defaultOption: GameControllerAction.rollRight.rawValue)
                        )
                    ),
                ], footer: nil),
                .init(header: CelestiaString("Thumbsticks", comment: "Settings for game controller thumbsticks"), rows: [
                    SettingItem(
                        name: CelestiaString("Enable Left Thumbstick", comment: "Setting item to control whether left thumbstick should be enabled"),
                        associatedItem: .prefSwitch(item:
                            AssociatedPreferenceSwitchItem(key: .gameControllerLeftThumbstickEnabled, defaultOn: true)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("Enable Right Thumbstick", comment: "Setting item to control whether right thumbstick should be enabled"),
                        associatedItem: .prefSwitch(item:
                            AssociatedPreferenceSwitchItem(key: .gameControllerRightThumbstickEnabled, defaultOn: true)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("Invert Horizontally", comment: "Invert game controller thumbstick axis horizontally"),
                        associatedItem: .prefSwitch(item:
                            AssociatedPreferenceSwitchItem(key: .gameControllerInvertX, defaultOn: false)
                        )
                    ),
                    SettingItem(
                        name: CelestiaString("Invert Vertically", comment: "Invert game controller thumbstick axis vertically"),
                        associatedItem: .prefSwitch(item:
                            AssociatedPreferenceSwitchItem(key: .gameControllerInvertY, defaultOn: false)
                        )
                    ),
                ], footer: nil),
                .init(header: nil, rows: [
                    SettingItem(
                        name: CelestiaString("Reset to Default", comment: "Reset celestia.cfg, data directory location"),
                        associatedItem: .prefReset
                    ),
                ], footer: nil),
            ]
        )
    )
)

public func advancedSettings(extraItems: [SettingItem]) -> SettingSection {
    var items = extraItems
    #if !os(visionOS)
    items.append(SettingItem(name: CelestiaString("Data Location", comment: "Title for celestia.cfg, data location setting"), associatedItem: .other(type: .dataLocation)))
    #endif
    items.append(contentsOf: [
        SettingItem(
            name: CelestiaString("Scripts", comment: "Script settings title"),
            associatedItem: .common(item:
                AssociatedCommonItem(
                    title: CelestiaString("Scripts", comment: "Script settings title"),
                    items: [
                        SettingItem(
                            name: CelestiaString("Script Run Mode", comment: "Setting for replacing scripts or running them concurrently"),
                            associatedItem: .selection(item:
                                AssociatedSelectionSingleItem(key: "scriptRunMode", options: [
                                    .init(name: CelestiaString("Replace Existing Scripts", comment: "Script run mode option"), value: 0),
                                    .init(name: CelestiaString("Run Concurrently", comment: "Script run mode option"), value: 1),
                                ], defaultOption: 0)
                            )
                        ),
                        SettingItem(
                            name: CelestiaString("Script System Access Policy", comment: "Policy for managing lua script's access to the system"),
                            subtitle: CelestiaString("Lua scripts' access to the file system", comment: "Note for Script System Access Policy"),
                            associatedItem: .selection(item:
                                AssociatedSelectionSingleItem(key: "scriptSystemAccessPolicy", options: [
                                    .init(name: CelestiaString("Ask", comment: "Script system access policy option"), value: 0),
                                    .init(name: CelestiaString("Allow", comment: "Script system access policy option"), value: 1),
                                    .init(name: CelestiaString("Deny", comment: "Script system access policy option"), value: 2),
                                ], defaultOption: 1)
                            )
                        )
                    ]
                )
            )
        )
    ])
    return SettingSection(title: CelestiaString("Advanced", comment: "Advanced setting items"), items: items)
}

@MainActor
public func miscSettings() -> SettingSection {
    return SettingSection(
        title: nil,
        items: [
            SettingItem(
                name: CelestiaString("Debug", comment: "Debug menu"),
                associatedItem: .common(item:
                    AssociatedCommonItem(
                        title: CelestiaString("Debug", comment: "Debug menu"),
                        items: [
                            SettingItem(
                                name: CelestiaString("Toggle FPS Display", comment: "Toggle FPS display on overlay"),
                                associatedItem: .action(item:
                                    AssociatedActionItem(action: 0x60)
                                )
                            ),
                            SettingItem(
                                name: CelestiaString("Toggle Console Display", comment: "Toggle console log display on overlay"),
                                associatedItem: .action(item:
                                    AssociatedActionItem(action: 0x7E)
                                )
                            )
                        ]
                    )
                )
            ),
            FeatureFlagsManager.labVisible ? SettingItem(name: CelestiaString("Lab", comment: "Experimental feature settings"), associatedItem: .other(type: .lab)) : nil,
            SettingItem(name: CelestiaString("About", comment: "About Celestia"), associatedItem: .other(type: .about))
        ].compactMap { $0 })
}

func labSettings(title: String) -> SettingCommonItem {
    typealias Override = FeatureFlagsManager.Override
    let options: [SettingPreferenceSelectionItem.Option] = [
        .init(name: CelestiaString("Default", comment: "Feature override"), value: Override.server.rawValue),
        .init(name: CelestiaString("On", comment: "Feature override"), value: Override.on.rawValue),
        .init(name: CelestiaString("Off", comment: "Feature override"), value: Override.off.rawValue)
    ]
    let rows = FeatureFlagsManager.labFlags.compactMap { flag -> SettingItem? in
        #if !os(iOS) || targetEnvironment(macCatalyst)
        if flag.key == .labSheetCloseButton { return nil }
        #endif
        return SettingItem(name: flag.name, associatedItem: .prefSelection(item: .init(key: flag.key, options: options, defaultOption: Override.server.rawValue)))
    }
    return SettingCommonItem(title: title, sections: [
        .init(header: nil, rows: rows, footer: nil),
        .init(header: nil, rows: [
            SettingItem(name: CelestiaString("Reset All Overrides", comment: "Reset experimental features"), associatedItem: .prefReset),
            SettingItem(name: CelestiaString("Hide Lab", comment: "Lab settings"), associatedItem: .hideLab)
        ], footer: CelestiaString("Configuration will take effect after a restart.", comment: "Change requires a restart"))
    ])
}

public func outputRenderSetting(featureFlags: FeatureFlags = .init(), extraSections: [AssociatedCommonItem.Section] = []) -> SettingItem {
    let autoExposure = SettingVisibilityCondition.coreInteger(key: "exposureMode", equals: 2)
    let bloomEnabled = SettingVisibilityCondition.corePositive(key: "bloomStrength")
    let spikes = CelestiaString("Diffraction Spikes", comment: "Output rendering setting")
    let flare = CelestiaString("Lens Flare", comment: "Output rendering setting")
    let sections = [
        AssociatedCommonItem.Section(header: nil, rows: [
            SettingItem(
                name: CelestiaString("Tone Mapping", comment: "Tone mapping setting"),
                associatedItem: .selection(
                    item: AssociatedSelectionSingleItem(
                        key: "toneMapping",
                        options: [
                            .init(name: CelestiaString("Off", comment: "Tone mapping mode"), value: 0),
                            .init(name: CelestiaString("Exponential", comment: "Tone mapping mode"), value: 1),
                            .init(name: CelestiaString("ACES (fitted)", comment: "Tone mapping mode"), value: 2),
                            .init(name: CelestiaString("Reinhard", comment: "Tone mapping mode"), value: 3),
                        ],
                        defaultOption: 0
                    )
                )
            ),
            SettingItem(
                name: CelestiaString("Exposure", comment: "Output rendering setting"),
                associatedItem: .slider(
                    item: AssociatedSliderItem(
                        key: "exposure",
                        minValue: 0.01,
                        maxValue: 100,
                        isLogarithmic: true
                    )
                ),
                visibilityCondition: .any([
                    .coreInteger(key: "toneMapping", equals: 1),
                    .coreInteger(key: "toneMapping", equals: 2),
                    .coreInteger(key: "toneMapping", equals: 3),
                ])
            ),
        ], footer: nil),
        AssociatedCommonItem.Section(header: nil, rows: [
            SettingItem(
                name: CelestiaString("Bloom Strength", comment: "Output rendering setting"),
                subtitle: CelestiaString("Adds a glow around bright objects. Set to 0 to turn it off or 1 to show only the glow.", comment: "Bloom strength description"),
                associatedItem: .slider(item: AssociatedSliderItem(key: "bloomStrength", minValue: 0, maxValue: 1, isLogarithmic: true))
            ),
            SettingItem(
                name: CelestiaString("Bloom Radius", comment: "Output rendering setting"),
                subtitle: CelestiaString("Higher values spread the glow farther from bright objects.", comment: "Bloom radius description"),
                associatedItem: .slider(item: AssociatedSliderItem(key: "bloomRadius", minValue: 0, maxValue: 0.9, step: 0.01)),
                visibilityCondition: bloomEnabled
            ),
            featureFlags.diffractionSpikes ? SettingItem(
                name: spikes,
                associatedItem: .checkmark(item: .init(name: spikes, key: "diffractionSpikes", representation: .switch)),
                visibilityCondition: bloomEnabled
            ) : nil,
            featureFlags.diffractionSpikes && featureFlags.lensFlare ? SettingItem(
                name: flare,
                associatedItem: .checkmark(item: .init(name: flare, key: "lensFlare", representation: .switch)),
                visibilityCondition: .all([bloomEnabled, .coreEnabled(key: "diffractionSpikes")])
            ) : nil,
        ].compactMap { $0 }, footer: nil),
        AssociatedCommonItem.Section(header: CelestiaString("Camera Exposure (Experimental)", comment: "Output rendering settings"), rows: [
            SettingItem(
                name: CelestiaString("Exposure Mode", comment: "Camera exposure setting"),
                associatedItem: .selection(item: AssociatedSelectionSingleItem(key: "exposureMode", options: [
                    .init(name: CelestiaString("Legacy", comment: "Exposure mode"), value: 0),
                    .init(name: CelestiaString("Manual", comment: "Exposure mode"), value: 1),
                    .init(name: CelestiaString("Auto", comment: "Exposure mode"), value: 2),
                ], defaultOption: 0))
            ),
            SettingItem(
                name: CelestiaString("Camera Exposure (EV)", comment: "Camera exposure setting"),
                subtitle: CelestiaString("Set exposure for the entire scene. Each increase of 1 EV doubles the exposure.", comment: "Manual exposure description"),
                associatedItem: .slider(item: AssociatedSliderItem(key: "cameraExposureEV", minValue: -40, maxValue: 40, step: 0.5)),
                visibilityCondition: .coreInteger(key: "exposureMode", equals: 1)
            ),
            SettingItem(
                name: CelestiaString("Exposure Compensation (EV)", comment: "Camera exposure setting"),
                subtitle: CelestiaString("Use positive values to brighten the automatic exposure or negative values to darken it.", comment: "Exposure compensation description"),
                associatedItem: .slider(item: AssociatedSliderItem(key: "autoExposureCompensation", minValue: -6, maxValue: 6, step: 0.25)),
                visibilityCondition: autoExposure
            ),
            SettingItem(
                name: CelestiaString("Metering Rate (Hz)", comment: "Camera exposure setting"),
                subtitle: CelestiaString("How often to measure scene brightness. Higher rates detect changes sooner but use more GPU power.", comment: "Metering rate description"),
                associatedItem: .selection(item: AssociatedSelectionSingleItem(
                    key: "autoExposureMeteringRate", options: (1...30).map { .init(name: String($0), value: $0) }, defaultOption: 15
                )),
                visibilityCondition: autoExposure
            ),
        ], footer: nil),
    ] + extraSections
    return SettingItem(
        name: CelestiaString("Output", comment: "Output rendering settings"),
        associatedItem: .common(
            item: AssociatedCommonItem(
                title: CelestiaString("Output", comment: "Output rendering settings"),
                sections: sections
            )
        )
    )
}
