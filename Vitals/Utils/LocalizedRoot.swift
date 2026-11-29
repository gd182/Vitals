//
//  LocalizedRoot.swift
//  Vitals
//
//  Created by gd182 on 8/25/26.
//

import SwiftUI

struct LocalizedRoot<Content: View>: View {
    @ObservedObject var langManager : LanguageManager
    @AppStorage(PreferenceKeys.appearance)
    private var appearance = PreferenceDefaults.appearance
    @ViewBuilder var content: () -> Content
    
    var body: some View {
        content()
            .environment(\.locale, langManager.locale)
            .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
    }
}
