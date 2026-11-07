// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - View Mode

enum ViewMode: String, CaseIterable {
    case list = "list"
    case icon = "icon"
    case thumbnail = "thumbnail"

    var displayName: String {
        switch self {
        case .list:
            return "List"
        case .icon:
            return "Icon"
        case .thumbnail:
            return "Thumbnail"
        }
    }
}