import Foundation
import StoreKit

public enum AppDistribution {
    public static var base: String {
        #if APPSTORE_BUILD
        return "appStore"
        #else
        return "sideload"
        #endif
    }

    public static var current: String {
        get async {
            #if APPSTORE_BUILD
            return value(regionCode: await Storefront.current?.countryCode)
            #else
            return base
            #endif
        }
    }

    static func value(regionCode: String?) -> String {
        #if APPSTORE_BUILD
        guard let regionCode else { return base }
        guard regionCode.utf8.count == 3,
              regionCode.utf8.allSatisfy({ (65...90).contains($0) }) else {
            NSLog("Ignoring malformed App Store region code")
            return base
        }
        return "\(base).\(regionCode)"
        #else
        return base
        #endif
    }
}
