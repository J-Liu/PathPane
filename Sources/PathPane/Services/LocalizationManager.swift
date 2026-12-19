// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - App Language

enum AppLanguage: String, CaseIterable, Sendable {
    case system = "system"
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"

    var displayName: String {
        switch self {
        case .system:
            return "System"
        case .english:
            return "English"
        case .simplifiedChinese:
            return "简体中文"
        case .traditionalChinese:
            return "繁體中文"
        }
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let languageChanged = Notification.Name("languageChanged")
}

// MARK: - Localization Helper

func L(_ key: String) -> String {
    return LocalizationManager.localizedString(for: key)
}

// MARK: - Localization Manager

enum LocalizationManager {
    
    // MARK: - Language Properties
    
    static var currentLanguage: AppLanguage {
        get {
            if let rawValue = UserDefaults.standard.string(forKey: "settings.language"),
               let language = AppLanguage(rawValue: rawValue) {
                return language
            }
            return .system
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "settings.language")
        }
    }
    
    static var effectiveLanguage: AppLanguage {
        let current = currentLanguage
        if current == .system {
            return detectSystemLanguage()
        }
        return current
    }
    
    private static func detectSystemLanguage() -> AppLanguage {
        let preferredLanguage = Locale.preferredLanguages.first ?? "en"
        if preferredLanguage.hasPrefix("zh-Hans") {
            return .simplifiedChinese
        } else if preferredLanguage.hasPrefix("zh-Hant") || preferredLanguage.hasPrefix("zh-TW") || preferredLanguage.hasPrefix("zh-HK") {
            return .traditionalChinese
        } else if preferredLanguage.hasPrefix("zh") {
            return .simplifiedChinese
        } else {
            return .english
        }
    }
    
    // MARK: - Public Methods
    
    static func setLanguage(_ language: AppLanguage) {
        currentLanguage = language
        NotificationCenter.default.post(name: .languageChanged, object: nil)
    }
    
    // MARK: - Localization Strings
    
    static func localizedString(for key: String) -> String {
        let language = effectiveLanguage
        return strings[key]?[language] ?? key
    }
    
    private static let strings: [String: [AppLanguage: String]] = [
        // Settings
        "settings.title": [
            .english: "Settings",
            .simplifiedChinese: "设置",
            .traditionalChinese: "設定"
        ],
        "settings.tab.general": [
            .english: "General",
            .simplifiedChinese: "通用",
            .traditionalChinese: "一般"
        ],
        "settings.tab.about": [
            .english: "About",
            .simplifiedChinese: "关于",
            .traditionalChinese: "關於"
        ],
        "settings.theme": [
            .english: "Theme",
            .simplifiedChinese: "主题",
            .traditionalChinese: "主題"
        ],
        "settings.theme.system": [
            .english: "System",
            .simplifiedChinese: "跟随系统",
            .traditionalChinese: "跟隨系統"
        ],
        "settings.theme.light": [
            .english: "Light",
            .simplifiedChinese: "浅色",
            .traditionalChinese: "淺色"
        ],
        "settings.theme.dark": [
            .english: "Dark",
            .simplifiedChinese: "深色",
            .traditionalChinese: "深色"
        ],
        "settings.language": [
            .english: "Language",
            .simplifiedChinese: "语言",
            .traditionalChinese: "語言"
        ],
        "settings.viewmode": [
            .english: "Default View Mode",
            .simplifiedChinese: "默认视图模式",
            .traditionalChinese: "預設視圖模式"
        ],
        "settings.openbehavior": [
            .english: "Open Behavior",
            .simplifiedChinese: "打开方式",
            .traditionalChinese: "開啟方式"
        ],
        "settings.about.version": [
            .english: "Version",
            .simplifiedChinese: "版本",
            .traditionalChinese: "版本"
        ],
        "settings.about.copyright": [
            .english: "Copyright © 2026 Jia Liu",
            .simplifiedChinese: "版权所有 © 2026 Jia Liu",
            .traditionalChinese: "版權所有 © 2026 Jia Liu"
        ],
        "settings.about.license": [
            .english: "License",
            .simplifiedChinese: "许可证",
            .traditionalChinese: "許可證"
        ],
        "settings.about.notice": [
            .english: "Notice",
            .simplifiedChinese: "声明",
            .traditionalChinese: "聲明"
        ],
        
        // View Modes
        "viewmode.icon": [
            .english: "Icons",
            .simplifiedChinese: "图标",
            .traditionalChinese: "圖示"
        ],
        "viewmode.list": [
            .english: "List",
            .simplifiedChinese: "列表",
            .traditionalChinese: "列表"
        ],
        "viewmode.columns": [
            .english: "Columns",
            .simplifiedChinese: "分栏",
            .traditionalChinese: "分欄"
        ],
        "viewmode.gallery": [
            .english: "Gallery",
            .simplifiedChinese: "画廊",
            .traditionalChinese: "畫廊"
        ],
        
        // Open Behavior
        "openbehavior.doubleClick": [
            .english: "Double Click",
            .simplifiedChinese: "双击",
            .traditionalChinese: "雙擊"
        ],
        "openbehavior.singleClick": [
            .english: "Single Click",
            .simplifiedChinese: "单击",
            .traditionalChinese: "單擊"
        ],
        
        // New Tab Location
        "newtab.desktop": [
            .english: "Desktop",
            .simplifiedChinese: "桌面",
            .traditionalChinese: "桌面"
        ],
        "newtab.downloads": [
            .english: "Downloads",
            .simplifiedChinese: "下载",
            .traditionalChinese: "下載"
        ],
        "newtab.documents": [
            .english: "Documents",
            .simplifiedChinese: "文稿",
            .traditionalChinese: "文件"
        ],
        "newtab.home": [
            .english: "User Home",
            .simplifiedChinese: "用户主目录",
            .traditionalChinese: "用戶主目錄"
        ],
        "newtab.other": [
            .english: "Other...",
            .simplifiedChinese: "其他...",
            .traditionalChinese: "其他..."
        ],
        "settings.newtab.location": [
            .english: "New Tab Opens:",
            .simplifiedChinese: "新标签页打开：",
            .traditionalChinese: "新分頁開啟："
        ],
        "settings.newtab.selectfolder": [
            .english: "Select a folder for new tabs",
            .simplifiedChinese: "选择新标签页打开的文件夹",
            .traditionalChinese: "選擇新分頁開啟的資料夾"
        ],
        
        // Update Frequency
        "update.frequency.everyLaunch": [
            .english: "Every Launch",
            .simplifiedChinese: "每次启动",
            .traditionalChinese: "每次啟動"
        ],
        "update.frequency.daily": [
            .english: "Daily",
            .simplifiedChinese: "每天",
            .traditionalChinese: "每天"
        ],
        "update.frequency.weekly": [
            .english: "Weekly",
            .simplifiedChinese: "每周",
            .traditionalChinese: "每週"
        ],
        "update.frequency.monthly": [
            .english: "Monthly",
            .simplifiedChinese: "每月",
            .traditionalChinese: "每月"
        ],
        "update.frequency.never": [
            .english: "Never",
            .simplifiedChinese: "从不",
            .traditionalChinese: "從不"
        ],
        "settings.update.frequency": [
            .english: "Check for updates",
            .simplifiedChinese: "检查更新",
            .traditionalChinese: "檢查更新"
        ],
        "settings.update.checkNow": [
            .english: "Check Now",
            .simplifiedChinese: "立即检查",
            .traditionalChinese: "立即檢查"
        ],
        "settings.update.checkForUpdates": [
            .english: "Check for Updates...",
            .simplifiedChinese: "检查更新...",
            .traditionalChinese: "檢查更新..."
        ],
        
        // Log
        "settings.log": [
            .english: "Log",
            .simplifiedChinese: "日志",
            .traditionalChinese: "日誌"
        ],
        "settings.log.enable": [
            .english: "Enable debug logging",
            .simplifiedChinese: "启用调试日志",
            .traditionalChinese: "啟用除錯日誌"
        ],
        "settings.log.path": [
            .english: "Log file path",
            .simplifiedChinese: "日志文件路径",
            .traditionalChinese: "日誌檔案路徑"
        ],
        
        // Common
        "OK": [
            .english: "OK",
            .simplifiedChinese: "确定",
            .traditionalChinese: "確定"
        ],
        "Cancel": [
            .english: "Cancel",
            .simplifiedChinese: "取消",
            .traditionalChinese: "取消"
        ],
        
        // Errors
        "error.trash.title": [
            .english: "Move to Trash Failed",
            .simplifiedChinese: "移至废纸篓失败",
            .traditionalChinese: "移至垃圾桶失敗"
        ],
        
        // Info Window
        "info.kind": [
            .english: "Kind:",
            .simplifiedChinese: "类型：",
            .traditionalChinese: "類型："
        ],
        "info.size": [
            .english: "Size:",
            .simplifiedChinese: "大小：",
            .traditionalChinese: "大小："
        ],
        "info.created": [
            .english: "Created:",
            .simplifiedChinese: "创建时间：",
            .traditionalChinese: "建立時間："
        ],
        "info.modified": [
            .english: "Modified:",
            .simplifiedChinese: "修改时间：",
            .traditionalChinese: "修改時間："
        ],
        "info.location": [
            .english: "Location:",
            .simplifiedChinese: "位置：",
            .traditionalChinese: "位置："
        ],
        "info.kind.folder": [
            .english: "Folder",
            .simplifiedChinese: "文件夹",
            .traditionalChinese: "檔案夾"
        ],
        "info.kind.file": [
            .english: "Document",
            .simplifiedChinese: "文件",
            .traditionalChinese: "文件"
        ],
        "info.kind.unknown": [
            .english: "Unknown",
            .simplifiedChinese: "未知",
            .traditionalChinese: "未知"
        ],
        "info.kind.calculating": [
            .english: "Calculating...",
            .simplifiedChinese: "计算中...",
            .traditionalChinese: "計算中..."
        ],
        
        // Conflict Dialog
        "conflict.title": [
            .english: "File Conflict",
            .simplifiedChinese: "文件冲突",
            .traditionalChinese: "檔案衝突"
        ],
        "conflict.message": [
            .english: "A file with the same name already exists. Do you want to replace it?",
            .simplifiedChinese: "已存在同名文件。您想要替换它吗？",
            .traditionalChinese: "已存在同名檔案。您想要取代它嗎？"
        ],
        "conflict.source": [
            .english: "Source",
            .simplifiedChinese: "源文件",
            .traditionalChinese: "來源檔案"
        ],
        "conflict.destination": [
            .english: "Destination",
            .simplifiedChinese: "目标文件",
            .traditionalChinese: "目標檔案"
        ],
        "conflict.replace": [
            .english: "Replace",
            .simplifiedChinese: "替换",
            .traditionalChinese: "取代"
        ],
        "conflict.keepBoth": [
            .english: "Keep Both",
            .simplifiedChinese: "保留两者",
            .traditionalChinese: "保留兩者"
        ],
        "conflict.cancel": [
            .english: "Cancel",
            .simplifiedChinese: "取消",
            .traditionalChinese: "取消"
        ],
        
        // Context Menu
        "menu.open": [
            .english: "Open",
            .simplifiedChinese: "打开",
            .traditionalChinese: "開啟"
        ],
        "menu.openWith": [
            .english: "Open With",
            .simplifiedChinese: "打开方式",
            .traditionalChinese: "開啟方式"
        ],
        "menu.openInNewTab": [
            .english: "Open in New Tab",
            .simplifiedChinese: "在新标签页中打开",
            .traditionalChinese: "在新分頁中開啟"
        ],
        "menu.quickLook": [
            .english: "Quick Look",
            .simplifiedChinese: "快速查看",
            .traditionalChinese: "快速查看"
        ],
        "menu.openEnclosingFolder": [
            .english: "Open Enclosing Folder",
            .simplifiedChinese: "打开所在文件夹",
            .traditionalChinese: "開啟所在檔案夾"
        ],
        "menu.getInfo": [
            .english: "Get Info",
            .simplifiedChinese: "显示简介",
            .traditionalChinese: "顯示簡介"
        ],
        "menu.rename": [
            .english: "Rename…",
            .simplifiedChinese: "重命名…",
            .traditionalChinese: "重新命名…"
        ],
        "menu.compress": [
            .english: "Compress",
            .simplifiedChinese: "压缩",
            .traditionalChinese: "壓縮"
        ],
        "menu.extractZip": [
            .english: "Extract ZIP",
            .simplifiedChinese: "解压ZIP",
            .traditionalChinese: "解壓ZIP"
        ],
        "menu.duplicate": [
            .english: "Duplicate",
            .simplifiedChinese: "复制",
            .traditionalChinese: "複製"
        ],
        "menu.cut": [
            .english: "Cut",
            .simplifiedChinese: "剪切",
            .traditionalChinese: "剪下"
        ],
        "menu.copy": [
            .english: "Copy",
            .simplifiedChinese: "拷贝",
            .traditionalChinese: "拷貝"
        ],
        "menu.copyPath": [
            .english: "Copy Path",
            .simplifiedChinese: "拷贝路径",
            .traditionalChinese: "拷貝路徑"
        ],
        "menu.tags": [
            .english: "Tags",
            .simplifiedChinese: "标签",
            .traditionalChinese: "標籤"
        ],
        "menu.moveToTrash": [
            .english: "Move to Trash",
            .simplifiedChinese: "移至废纸篓",
            .traditionalChinese: "移至垃圾桶"
        ],
        "menu.newFolder": [
            .english: "New Folder",
            .simplifiedChinese: "新建文件夹",
            .traditionalChinese: "新建檔案夾"
        ],
        "menu.newTextFile": [
            .english: "New Text File",
            .simplifiedChinese: "新建文本文件",
            .traditionalChinese: "新建文字檔案"
        ],
        "menu.paste": [
            .english: "Paste",
            .simplifiedChinese: "粘贴",
            .traditionalChinese: "貼上"
        ],
        "menu.moveHere": [
            .english: "Move Here",
            .simplifiedChinese: "移动到这里",
            .traditionalChinese: "移動到這裡"
        ],
        "menu.addToSidebar": [
            .english: "Add to Sidebar",
            .simplifiedChinese: "添加到侧边栏",
            .traditionalChinese: "加入到側邊欄"
        ],
        "menu.showHiddenFiles": [
            .english: "Show Hidden Files",
            .simplifiedChinese: "显示隐藏文件",
            .traditionalChinese: "顯示隱藏檔案"
        ],
        "menu.hideHiddenFiles": [
            .english: "Hide Hidden Files",
            .simplifiedChinese: "隐藏隐藏文件",
            .traditionalChinese: "隱藏隱藏檔案"
        ],
        "menu.refresh": [
            .english: "Refresh",
            .simplifiedChinese: "刷新",
            .traditionalChinese: "重新整理"
        ],
        "menu.viewMode": [
            .english: "View Mode",
            .simplifiedChinese: "显示模式",
            .traditionalChinese: "顯示模式"
        ],
        "menu.sortBy": [
            .english: "Sort By",
            .simplifiedChinese: "排序方式",
            .traditionalChinese: "排序方式"
        ],
        "menu.sortByName": [
            .english: "Name",
            .simplifiedChinese: "名称",
            .traditionalChinese: "名稱"
        ],
        "menu.sortBySize": [
            .english: "Size",
            .simplifiedChinese: "大小",
            .traditionalChinese: "大小"
        ],
        "menu.sortByDate": [
            .english: "Date Modified",
            .simplifiedChinese: "修改日期",
            .traditionalChinese: "修改日期"
        ],
        "menu.sortByKind": [
            .english: "Kind",
            .simplifiedChinese: "类型",
            .traditionalChinese: "類型"
        ],
        
        // Status Bar
        "status.items": [
            .english: "items",
            .simplifiedChinese: "个项目",
            .traditionalChinese: "個項目"
        ],
        "status.selected": [
            .english: "selected",
            .simplifiedChinese: "个已选中",
            .traditionalChinese: "個已選取"
        ],
        "status.searching": [
            .english: "Searching...",
            .simplifiedChinese: "搜索中...",
            .traditionalChinese: "搜尋中..."
        ],
        
        // Empty State
        "empty.noItems": [
            .english: "No items",
            .simplifiedChinese: "没有项目",
            .traditionalChinese: "沒有項目"
        ],
        "empty.noResults": [
            .english: "No results found",
            .simplifiedChinese: "未找到结果",
            .traditionalChinese: "未找到結果"
        ],
        
        // Menu
        "menu.file": [
            .english: "File",
            .simplifiedChinese: "文件",
            .traditionalChinese: "檔案"
        ],
        "menu.edit": [
            .english: "Edit",
            .simplifiedChinese: "编辑",
            .traditionalChinese: "編輯"
        ],
        "menu.view": [
            .english: "View",
            .simplifiedChinese: "显示",
            .traditionalChinese: "顯示"
        ],
        "menu.go": [
            .english: "Go",
            .simplifiedChinese: "前往",
            .traditionalChinese: "前往"
        ],
        "menu.window": [
            .english: "Window",
            .simplifiedChinese: "窗口",
            .traditionalChinese: "視窗"
        ],
        "menu.help": [
            .english: "Help",
            .simplifiedChinese: "帮助",
            .traditionalChinese: "輔助說明"
        ],
        "menu.newWindow": [
            .english: "New Window",
            .simplifiedChinese: "新建窗口",
            .traditionalChinese: "新增視窗"
        ],
        "menu.newTab": [
            .english: "New Tab",
            .simplifiedChinese: "新建标签页",
            .traditionalChinese: "新增分頁"
        ],
        "menu.closeTab": [
            .english: "Close Tab",
            .simplifiedChinese: "关闭标签页",
            .traditionalChinese: "關閉分頁"
        ],
        "menu.closeWindow": [
            .english: "Close Window",
            .simplifiedChinese: "关闭窗口",
            .traditionalChinese: "關閉視窗"
        ],
        "menu.settings": [
            .english: "Settings...",
            .simplifiedChinese: "设置...",
            .traditionalChinese: "設定..."
        ],
        "menu.about": [
            .english: "About PathPane",
            .simplifiedChinese: "关于 PathPane",
            .traditionalChinese: "關於 PathPane"
        ],
        "menu.checkForUpdates": [
            .english: "Check for Updates...",
            .simplifiedChinese: "检查更新...",
            .traditionalChinese: "檢查更新..."
        ],
        
        // Sidebar
        "sidebar.favorites": [
            .english: "Favorites",
            .simplifiedChinese: "个人收藏",
            .traditionalChinese: "個人收藏"
        ],
        "sidebar.tags": [
            .english: "Tags",
            .simplifiedChinese: "标签",
            .traditionalChinese: "標籤"
        ],
        "sidebar.locations": [
            .english: "Locations",
            .simplifiedChinese: "位置",
            .traditionalChinese: "位置"
        ],
        
        // Tab Bar
        "tab.newTab": [
            .english: "New Tab",
            .simplifiedChinese: "新标签页",
            .traditionalChinese: "新分頁"
        ]
    ]
}