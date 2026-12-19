// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Toolbar Item Identifiers

enum ToolbarItemIdentifier: String {
    case navigation = "navigation"
    case viewMode = "viewMode"
    case sort = "sort"
    case share = "share"
    case tags = "tags"
    case actions = "actions"
    case search = "search"

    var identifier: NSToolbarItem.Identifier {
        NSToolbarItem.Identifier(rawValue)
    }
}

// MARK: - Toolbar Builder

@MainActor
struct ToolbarBuilder {
    
    // MARK: - Build Toolbar
    
    static func buildToolbar(delegate: NSToolbarDelegate) -> NSToolbar {
        let toolbar = NSToolbar(identifier: "MainToolbar")
        toolbar.delegate = delegate
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        
        return toolbar
    }
    
    // MARK: - Navigation Control Group
    
    static func createNavigationGroup(target: AnyObject, backAction: Selector, forwardAction: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: ToolbarItemIdentifier.navigation.identifier)
        item.label = L("toolbar.navigation")
        item.paletteLabel = L("toolbar.navigation")
        
        // Create a segmented control for back/forward
        let segmentedControl = NSSegmentedControl()
        segmentedControl.segmentCount = 2
        segmentedControl.trackingMode = .momentary
        segmentedControl.segmentStyle = .rounded
        
        // Back button
        let backImage = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: L("menu.back"))
        segmentedControl.setImage(backImage, forSegment: 0)
        segmentedControl.setToolTip(L("menu.back"), forSegment: 0)
        segmentedControl.setWidth(28, forSegment: 0)
        
        // Forward button
        let forwardImage = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: L("menu.forward"))
        segmentedControl.setImage(forwardImage, forSegment: 1)
        segmentedControl.setToolTip(L("menu.forward"), forSegment: 1)
        segmentedControl.setWidth(28, forSegment: 1)
        
        segmentedControl.target = target
        segmentedControl.action = #selector(NavigationControlHandler.navigationAction(_:))
        segmentedControl.frame = NSRect(x: 0, y: 0, width: 60, height: 28)
        
        // Create a handler object to store the actions
        let handler = NavigationControlHandler(target: target, backAction: backAction, forwardAction: forwardAction)
        segmentedControl.target = handler
        
        // Store handler as represented object
        item.view = segmentedControl
        objc_setAssociatedObject(item, "handler", handler, .OBJC_ASSOCIATION_RETAIN)
        
        return item
    }
    
    // MARK: - View Mode Picker
    
    static func createViewModePicker(target: AnyObject, action: Selector, currentMode: ViewMode) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: ToolbarItemIdentifier.viewMode.identifier)
        item.label = L("menu.view")
        item.paletteLabel = L("toolbar.viewMode")
        
        let segmentedControl = NSSegmentedControl()
        segmentedControl.segmentCount = ViewMode.allCases.count
        segmentedControl.trackingMode = .selectOne
        segmentedControl.segmentStyle = .rounded
        
        for (index, mode) in ViewMode.allCases.enumerated() {
            let image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: mode.displayName)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
            segmentedControl.setImage(image, forSegment: index)
            segmentedControl.setToolTip(mode.displayName, forSegment: index)
            segmentedControl.setWidth(34, forSegment: index)
        }
        
        // Set selection based on current mode
        if let index = ViewMode.allCases.firstIndex(of: currentMode) {
            segmentedControl.selectedSegment = index
        }
        
        segmentedControl.target = target
        segmentedControl.action = action
        segmentedControl.frame = NSRect(x: 0, y: 0, width: CGFloat(ViewMode.allCases.count * 34 + (ViewMode.allCases.count - 1) * 4), height: 28)
        
        item.view = segmentedControl
        
        return item
    }
    
    // MARK: - Sort Menu Button
    
    static func createSortMenuButton(target: AnyObject, sortAction: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: ToolbarItemIdentifier.sort.identifier)
        item.label = L("toolbar.sort")
        item.paletteLabel = L("toolbar.sort")
        item.toolTip = L("toolbar.sort")
        
        let menuButton = NSButton()
        menuButton.image = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: L("toolbar.sort"))
        menuButton.bezelStyle = .inline
        menuButton.isBordered = false
        menuButton.imagePosition = .imageOnly
        
        let menu = NSMenu()
        
        // Sort by options
        let sortByItem = NSMenuItem(title: L("menu.sortBy"), action: nil, keyEquivalent: "")
        let sortByRelevance = NSMenuItem(title: L("menu.sortByRelevance"), action: sortAction, keyEquivalent: "")
        sortByRelevance.representedObject = "relevance"
        let sortByName = NSMenuItem(title: L("menu.sortByName"), action: sortAction, keyEquivalent: "")
        sortByName.representedObject = "name"
        let sortBySize = NSMenuItem(title: L("menu.sortBySize"), action: sortAction, keyEquivalent: "")
        sortBySize.representedObject = "size"
        let sortByDateModified = NSMenuItem(title: L("menu.sortByDate"), action: sortAction, keyEquivalent: "")
        sortByDateModified.representedObject = "dateModified"
        let sortByDateCreated = NSMenuItem(title: L("menu.sortByDateCreated"), action: sortAction, keyEquivalent: "")
        sortByDateCreated.representedObject = "dateCreated"
        let sortByKind = NSMenuItem(title: L("menu.sortByKind"), action: sortAction, keyEquivalent: "")
        sortByKind.representedObject = "kind"
        
        sortByItem.submenu = NSMenu()
        sortByItem.submenu?.addItem(sortByRelevance)
        sortByItem.submenu?.addItem(sortByName)
        sortByItem.submenu?.addItem(sortBySize)
        sortByItem.submenu?.addItem(sortByDateModified)
        sortByItem.submenu?.addItem(sortByDateCreated)
        sortByItem.submenu?.addItem(sortByKind)
        
        menu.addItem(sortByItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Ascending/Descending
        let ascendingItem = NSMenuItem(title: L("menu.ascending"), action: sortAction, keyEquivalent: "")
        ascendingItem.representedObject = "ascending"
        menu.addItem(ascendingItem)
        
        let descendingItem = NSMenuItem(title: L("menu.descending"), action: sortAction, keyEquivalent: "")
        descendingItem.representedObject = "descending"
        menu.addItem(descendingItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Show hidden files
        let showHiddenItem = NSMenuItem(title: L("menu.showHiddenFiles"), action: sortAction, keyEquivalent: "")
        showHiddenItem.representedObject = "hidden"
        menu.addItem(showHiddenItem)
        
        menuButton.menu = menu
        menuButton.frame = NSRect(x: 0, y: 0, width: 28, height: 28)
        
        item.view = menuButton
        
        return item
    }
    
    // MARK: - Share Button
    
    static func createShareButton(target: AnyObject, action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: ToolbarItemIdentifier.share.identifier)
        item.label = L("toolbar.share")
        item.paletteLabel = L("toolbar.share")
        item.toolTip = L("toolbar.share")
        
        let button = NSButton()
        button.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: L("toolbar.share"))
        button.bezelStyle = .inline
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.target = target
        button.action = action
        button.frame = NSRect(x: 0, y: 0, width: 28, height: 28)
        
        item.view = button
        
        return item
    }
    
    // MARK: - Tags Button
    
    static func createTagsButton(target: AnyObject, action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: ToolbarItemIdentifier.tags.identifier)
        item.label = L("menu.tags")
        item.paletteLabel = L("menu.tags")
        item.toolTip = L("menu.tags")
        
        let menuButton = NSButton()
        menuButton.image = NSImage(systemSymbolName: "tag", accessibilityDescription: L("menu.tags"))
        menuButton.bezelStyle = .inline
        menuButton.isBordered = false
        menuButton.imagePosition = .imageOnly
        
        let menu = NSMenu()
        
        let colors = [("Red", NSColor.systemRed), ("Orange", NSColor.systemOrange), ("Yellow", NSColor.systemYellow),
                      ("Green", NSColor.systemGreen), ("Blue", NSColor.systemBlue), ("Purple", NSColor.systemPurple),
                      ("Gray", NSColor.systemGray)]
        
        for (name, color) in colors {
            let localizedKey = "tag.color.\(name.lowercased())"
            let menuItem = NSMenuItem(title: L(localizedKey), action: action, keyEquivalent: "")
            menuItem.representedObject = name
            menuItem.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: L(localizedKey))?
                .tinted(with: color)
            menu.addItem(menuItem)
        }
        
        menuButton.menu = menu
        menuButton.frame = NSRect(x: 0, y: 0, width: 28, height: 28)
        
        item.view = menuButton
        
        return item
    }
    
    // MARK: - Actions Menu Button
    
    static func createActionsMenuButton(target: AnyObject, actions: [(String, Selector, Bool)]) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: ToolbarItemIdentifier.actions.identifier)
        item.label = L("toolbar.actions")
        item.paletteLabel = L("toolbar.actions")
        item.toolTip = L("toolbar.actions")
        
        let menuButton = NSButton()
        menuButton.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: L("toolbar.actions"))
        menuButton.bezelStyle = .inline
        menuButton.isBordered = false
        menuButton.imagePosition = .imageOnly
        
        let menu = NSMenu()
        
        for (title, action, enabled) in actions {
            let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
            menuItem.target = target
            menuItem.isEnabled = enabled
            menu.addItem(menuItem)
        }
        
        menuButton.menu = menu
        menuButton.frame = NSRect(x: 0, y: 0, width: 28, height: 28)
        
        item.view = menuButton
        
        return item
    }
    
    // MARK: - Search Field
    
    static func createSearchField(target: AnyObject, action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: ToolbarItemIdentifier.search.identifier)
        item.label = L("toolbar.search")
        item.paletteLabel = L("toolbar.search")
        item.toolTip = L("toolbar.search")
        
        let searchField = NSSearchField()
        searchField.placeholderString = L("toolbar.search")
        searchField.target = target
        searchField.action = action
        searchField.bezelStyle = .roundedBezel
        searchField.isBezeled = true
        searchField.frame = NSRect(x: 0, y: 0, width: 150, height: 24)
        
        item.view = searchField
        
        return item
    }
    
    // MARK: - Create Toolbar Item
    
    static func createToolbarItem(
        identifier: ToolbarItemIdentifier,
        label: String,
        symbol: String
    ) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier.identifier)
        item.label = label
        item.paletteLabel = label
        item.toolTip = label
        
        // Create button with SF Symbol
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) {
            image.isTemplate = true
            item.image = image
        }
        
        return item
    }
}

// MARK: - Navigation Control Handler

@objc class NavigationControlHandler: NSObject {
    weak var target: AnyObject?
    var backAction: Selector
    var forwardAction: Selector
    
    init(target: AnyObject, backAction: Selector, forwardAction: Selector) {
        self.target = target
        self.backAction = backAction
        self.forwardAction = forwardAction
    }
    
    @objc @MainActor func navigationAction(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case 0:
            target?.performSelector(onMainThread: backAction, with: nil, waitUntilDone: false)
        case 1:
            target?.performSelector(onMainThread: forwardAction, with: nil, waitUntilDone: false)
        default:
            break
        }
    }
}

// MARK: - NSImage Tinting Extension

extension NSImage {
    func tinted(with color: NSColor) -> NSImage {
        let image = self.copy() as! NSImage
        image.lockFocus()
        color.set()
        let imageRect = NSRect(origin: .zero, size: image.size)
        imageRect.fill(using: .sourceAtop)
        image.unlockFocus()
        return image
    }
}