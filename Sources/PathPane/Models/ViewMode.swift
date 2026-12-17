// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - View Mode

enum ViewMode: String, CaseIterable {
    case icon = "icon"
    case list = "list"
    case columns = "columns"
    case gallery = "gallery"

    var displayName: String {
        switch self {
        case .icon:
            return "Icons"
        case .list:
            return "List"
        case .columns:
            return "Columns"
        case .gallery:
            return "Gallery"
        }
    }
    
    var symbol: String {
        switch self {
        case .icon:
            return "square.grid.2x2"
        case .list:
            return "list.bullet"
        case .columns:
            return "rectangle.split.3x1"
        case .gallery:
            return "rectangle.bottomthird.inset.filled"
        }
    }
}