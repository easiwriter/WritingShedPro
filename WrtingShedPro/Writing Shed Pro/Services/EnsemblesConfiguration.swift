//
//  EnsemblesConfiguration.swift
//  Writing Shed Pro
//
//  Created by Copilot on 03/07/2026.
//

import Foundation
import Ensembles

enum EnsemblesConfiguration {
    private static var didConfigure = false

    static func configure() {
        guard !didConfigure else { return }

        if let licenseKey = Bundle.main.object(forInfoDictionaryKey: "EnsemblesLicenseKey") as? String,
           !licenseKey.isEmpty,
           !licenseKey.hasPrefix("$(") {
            EnsemblesLicense.activate(licenseKey)
        } else {
            assertionFailure("EnsemblesLicenseKey is missing from the app configuration")
        }

        #if DEBUG
        setLoggingLevel(.verbose)
        #endif

        didConfigure = true
    }
}
