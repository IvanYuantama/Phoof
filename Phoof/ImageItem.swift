//
//  ImageItem.swift
//  Phoof
//
//  Created by Ivan Yuantama Pradipta on 19/04/26.
//

import SwiftUI


struct ImageItem: Identifiable {
    let id: UUID = UUID()
    let image: UIImage
    var name: String
    var timestamp: Date
    var timeToDelete: Date
    var daysToDeleted: Int

    init(image: UIImage, name: String, timestamp: Date, daysToDeleted: Int) {
        self.image = image
        self.name = name
        self.timestamp = timestamp
        self.daysToDeleted = daysToDeleted
        self.timeToDelete = ImageItem.calculateTimeToDelete(timestamp: timestamp, daysToDeleted: daysToDeleted)
    }

    static func calculateTimeToDelete(timestamp: Date, daysToDeleted: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: daysToDeleted, to: timestamp) ?? Date()
    }

    
    var timeLeftLabel: String {
        let now = Date()

        if timeToDelete <= now {
            return "Expired"
        }

        let components = Calendar.current.dateComponents([.day, .hour], from: now, to: timeToDelete)

        let days = components.day ?? 0
        let hours = components.hour ?? 0

        if days > 0 {
            return "\(days)d left"
        } else if hours > 0 {
            return "\(hours)h left"
        } else {
            return "< 1h left"
        }
    }

    var isExpired: Bool { timeToDelete <= Date() }
}
