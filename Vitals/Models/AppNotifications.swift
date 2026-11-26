//
//  AppNotifications.swift
//  Vitals
//
//  Created by gd182 on 11/26/26.
//

import Foundation

extension Notification.Name {
    nonisolated static let vitalsShowSetup =
        Notification.Name("VitalsShowSetup")

    nonisolated static let vitalsShowReleaseNotes =
        Notification.Name("VitalsShowReleaseNotes")
}