//
//  NotificationName+.swift
//  LeafLog
//
//  Created by OpenAI Codex on 5/20/26.
//

import Foundation

extension Notification.Name {
    static let communityPostCreated = Notification.Name("communityPostCreated")
    static let communityPostDeleted = Notification.Name("communityPostDeleted")
    static let leafLogRemoteNotificationReceived = Notification.Name("leafLogRemoteNotificationReceived")
    static let leafLogNotificationReadStateChanged = Notification.Name("leafLogNotificationReadStateChanged")
}
