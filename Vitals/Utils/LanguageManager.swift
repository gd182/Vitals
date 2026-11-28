//
//  LanguageManager.swift
//  Vitals
//
//  Created by gd182 on 8/25/26.
//

import SwiftUI
import Combine

class LanguageManager: ObservableObject {
    @Published var locale: Locale
    @AppStorage(PreferenceKeys.appLanguage)
    var appLanguage: String = PreferenceDefaults.appLanguage {
        didSet {
            locale = Locale(identifier: appLanguage)
        }
    }
    
    init() {
        locale = Locale(identifier: UserDefaults.standard.string(forKey: PreferenceKeys.appLanguage) ?? PreferenceDefaults.appLanguage)
    }
}
