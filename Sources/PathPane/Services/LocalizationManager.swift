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

func L(_ key: String, _ args: CVarArg...) -> String {
    let format = LocalizationManager.localizedString(for: key)
    return String(format: format, arguments: args)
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
        "settings.tab.servers": [
            .english: "Servers",
            .simplifiedChinese: "服务器",
            .traditionalChinese: "伺服器"
        ],
        "settings.servers.name": [
            .english: "Name",
            .simplifiedChinese: "名称",
            .traditionalChinese: "名稱"
        ],
        "settings.servers.type": [
            .english: "Type",
            .simplifiedChinese: "类型",
            .traditionalChinese: "類型"
        ],
        "settings.servers.address": [
            .english: "Address",
            .simplifiedChinese: "地址",
            .traditionalChinese: "地址"
        ],
        "settings.servers.status": [
            .english: "Status",
            .simplifiedChinese: "状态",
            .traditionalChinese: "狀態"
        ],
        "settings.servers.default": [
            .english: "Default",
            .simplifiedChinese: "默认",
            .traditionalChinese: "預設"
        ],
        "settings.servers.edit": [
            .english: "Edit",
            .simplifiedChinese: "编辑",
            .traditionalChinese: "編輯"
        ],
        "settings.servers.delete": [
            .english: "Delete",
            .simplifiedChinese: "删除",
            .traditionalChinese: "刪除"
        ],
        "settings.servers.setdefault": [
            .english: "Set Default",
            .simplifiedChinese: "设为默认",
            .traditionalChinese: "設為預設"
        ],
        "settings.servers.new": [
            .english: "New",
            .simplifiedChinese: "新建",
            .traditionalChinese: "新建"
        ],
        "settings.servers.clearAll": [
            .english: "Clear All",
            .simplifiedChinese: "清空",
            .traditionalChinese: "清空"
        ],
        "settings.servers.clearAll.confirm": [
            .english: "Clear all servers?",
            .simplifiedChinese: "清空所有服务器？",
            .traditionalChinese: "清空所有伺服器？"
        ],
        "settings.servers.clearAll.message": [
            .english: "All server configurations and saved passwords will be deleted.",
            .simplifiedChinese: "所有服务器配置和已保存的密码将被删除。",
            .traditionalChinese: "所有伺服器配置和已儲存的密碼將被刪除。"
        ],
        "settings.servers.delete.confirm": [
            .english: "Delete server?",
            .simplifiedChinese: "删除服务器？",
            .traditionalChinese: "刪除伺服器？"
        ],
        "settings.servers.test": [
            .english: "Test",
            .simplifiedChinese: "测试",
            .traditionalChinese: "測試"
        ],
        "settings.servers.save": [
            .english: "Save",
            .simplifiedChinese: "保存",
            .traditionalChinese: "儲存"
        ],
        "connection.error.missingHost": [
            .english: "Missing Host",
            .simplifiedChinese: "缺少主机地址",
            .traditionalChinese: "缺少主機位址"
        ],
        "connection.error.missingHost.message": [
            .english: "Please enter a host address.",
            .simplifiedChinese: "请输入主机地址。",
            .traditionalChinese: "請輸入主機位址。"
        ],
        "connection.error.duplicateName": [
            .english: "Duplicate Name",
            .simplifiedChinese: "名称重复",
            .traditionalChinese: "名稱重複"
        ],
        "connection.error.duplicateName.message": [
            .english: "A server with name \"%@\" already exists. Please use a different name.",
            .simplifiedChinese: "名为「%@」的服务器已存在。请使用不同的名称。",
            .traditionalChinese: "名為「%@」的伺服器已存在。請使用不同的名稱。"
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
        "newtab.currentTab": [
            .english: "Current Directory",
            .simplifiedChinese: "当前目录",
            .traditionalChinese: "當前目錄"
        ],
        "settings.newwindow.location": [
            .english: "New Window Opens:",
            .simplifiedChinese: "新窗口打开：",
            .traditionalChinese: "新視窗開啟："
        ],
        "settings.newwindow.selectfolder": [
            .english: "Select a folder for new windows",
            .simplifiedChinese: "选择新窗口打开的文件夹",
            .traditionalChinese: "選擇新視窗開啟的資料夾"
        ],
        "settings.newtab.location": [
            .english: "New Tab Opens:",
            .simplifiedChinese: "新标签页打开：",
            .traditionalChinese: "新分頁開啟："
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
        "Delete": [
            .english: "Delete",
            .simplifiedChinese: "删除",
            .traditionalChinese: "刪除"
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
        "menu.makeAlias": [
            .english: "Make Alias",
            .simplifiedChinese: "制作替身",
            .traditionalChinese: "製作替身"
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
        "menu.clear": [
            .english: "Clear",
            .simplifiedChinese: "清除",
            .traditionalChinese: "清除"
        ],
        "menu.clearTag": [
            .english: "Clear Tag",
            .simplifiedChinese: "清除标签",
            .traditionalChinese: "清除標籤"
        ],
        "menu.moveToTrash": [
            .english: "Move to Trash",
            .simplifiedChinese: "移至废纸篓",
            .traditionalChinese: "移至垃圾桶"
        ],
        "menu.putBack": [
            .english: "Put Back",
            .simplifiedChinese: "放回原处",
            .traditionalChinese: "放回原處"
        ],
        "menu.deleteImmediately": [
            .english: "Delete Immediately",
            .simplifiedChinese: "立即删除",
            .traditionalChinese: "立即刪除"
        ],
        "menu.emptyTrash": [
            .english: "Empty Trash",
            .simplifiedChinese: "清倒废纸篓",
            .traditionalChinese: "清倒垃圾桶"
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
        "menu.pasteItems": [
            .english: "Paste Items",
            .simplifiedChinese: "粘贴项目",
            .traditionalChinese: "貼上項目"
        ],
        "menu.moveHere": [
            .english: "Move Here",
            .simplifiedChinese: "移动到这里",
            .traditionalChinese: "移動到這裡"
        ],
        "menu.moveItemsHere": [
            .english: "Move Items Here",
            .simplifiedChinese: "移动项目到这里",
            .traditionalChinese: "移動項目到這裡"
        ],
        "menu.addToSidebar": [
            .english: "Add to Sidebar",
            .simplifiedChinese: "添加到侧边栏",
            .traditionalChinese: "加入到側邊欄"
        ],
        "menu.addFolderToSidebar": [
            .english: "Add Folder to Sidebar",
            .simplifiedChinese: "将文件夹添加到侧边栏",
            .traditionalChinese: "將檔案夾加入到側邊欄"
        ],
        "menu.newFolderWithSelection": [
            .english: "New Folder with Selection",
            .simplifiedChinese: "用所选项目新建文件夹",
            .traditionalChinese: "用所選項目新建檔案夾"
        ],
        "menu.noApplications": [
            .english: "No Applications Available",
            .simplifiedChinese: "没有可用的应用程序",
            .traditionalChinese: "沒有可用的應用程式"
        ],
        "menu.other": [
            .english: "Other...",
            .simplifiedChinese: "其他...",
            .traditionalChinese: "其他..."
        ],
        "menu.selectAppToOpen": [
            .english: "Select an application to open \"%@\"",
            .simplifiedChinese: "选择应用程序来打开 \"%@\"",
            .traditionalChinese: "選擇應用程式來開啟 \"%@\""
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
        ],
        
        // Menu - App Menu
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
        "menu.settings": [
            .english: "Settings...",
            .simplifiedChinese: "设置...",
            .traditionalChinese: "設定..."
        ],
        "menu.hide": [
            .english: "Hide PathPane",
            .simplifiedChinese: "隐藏 PathPane",
            .traditionalChinese: "隱藏 PathPane"
        ],
        "menu.hideOthers": [
            .english: "Hide Others",
            .simplifiedChinese: "隐藏其他",
            .traditionalChinese: "隱藏其他"
        ],
        "menu.showAll": [
            .english: "Show All",
            .simplifiedChinese: "显示全部",
            .traditionalChinese: "顯示全部"
        ],
        "menu.quit": [
            .english: "Quit PathPane",
            .simplifiedChinese: "退出 PathPane",
            .traditionalChinese: "結束 PathPane"
        ],
        
        // Menu - File
        "menu.openFile": [
            .english: "Open...",
            .simplifiedChinese: "打开...",
            .traditionalChinese: "開啟..."
        ],
        "menu.connectToServer": [
            .english: "Connect to Server",
            .simplifiedChinese: "连接服务器",
            .traditionalChinese: "連接伺服器"
        ],
        "menu.servers": [
            .english: "Servers",
            .simplifiedChinese: "服务器",
            .traditionalChinese: "伺服器"
        ],
        "menu.noServersConfigured": [
            .english: "No Servers Configured",
            .simplifiedChinese: "未配置服务器",
            .traditionalChinese: "未設定伺服器"
        ],
        "menu.newConnection": [
            .english: "New Connection",
            .simplifiedChinese: "新建连接",
            .traditionalChinese: "新增連線"
        ],
        "menu.quickConnect": [
            .english: "Quick Connect to Default",
            .simplifiedChinese: "快速连接默认服务器",
            .traditionalChinese: "快速連線預設伺服器"
        ],
        "menu.disconnect": [
            .english: "Disconnect",
            .simplifiedChinese: "断开连接",
            .traditionalChinese: "中斷連線"
        ],
        "menu.default": [
            .english: "Default",
            .simplifiedChinese: "默认",
            .traditionalChinese: "預設"
        ],
        
        // Menu - Edit
        "menu.undo": [
            .english: "Undo",
            .simplifiedChinese: "撤销",
            .traditionalChinese: "還原"
        ],
        "menu.redo": [
            .english: "Redo",
            .simplifiedChinese: "重做",
            .traditionalChinese: "重做"
        ],
        "menu.selectAll": [
            .english: "Select All",
            .simplifiedChinese: "全选",
            .traditionalChinese: "全選"
        ],
        
        // Menu - View
        "menu.toggleSidebar": [
            .english: "Toggle Sidebar",
            .simplifiedChinese: "切换侧边栏",
            .traditionalChinese: "切換側邊欄"
        ],
        "menu.nextTab": [
            .english: "Show Next Tab",
            .simplifiedChinese: "显示下一个标签页",
            .traditionalChinese: "顯示下一個分頁"
        ],
        "menu.previousTab": [
            .english: "Show Previous Tab",
            .simplifiedChinese: "显示上一个标签页",
            .traditionalChinese: "顯示上一個分頁"
        ],
        "menu.dualPaneMode": [
            .english: "Dual Pane Mode",
            .simplifiedChinese: "双栏模式",
            .traditionalChinese: "雙欄模式"
        ],
        "menu.dualPane": [
            .english: "Dual Pane",
            .simplifiedChinese: "双栏",
            .traditionalChinese: "雙欄"
        ],
        "menu.viewAsIcons": [
            .english: "as Icons",
            .simplifiedChinese: "图标模式",
            .traditionalChinese: "圖示模式"
        ],
        "menu.viewAsList": [
            .english: "as List",
            .simplifiedChinese: "列表模式",
            .traditionalChinese: "列表模式"
        ],
        "menu.viewAsColumns": [
            .english: "as Columns",
            .simplifiedChinese: "分栏模式",
            .traditionalChinese: "分欄模式"
        ],
        "menu.viewAsGallery": [
            .english: "as Gallery",
            .simplifiedChinese: "画廊模式",
            .traditionalChinese: "畫廊模式"
        ],
        
        // Menu - Go
        "menu.back": [
            .english: "Back",
            .simplifiedChinese: "后退",
            .traditionalChinese: "上一頁"
        ],
        "menu.forward": [
            .english: "Forward",
            .simplifiedChinese: "前进",
            .traditionalChinese: "下一頁"
        ],
        "menu.enclosingFolder": [
            .english: "Enclosing Folder",
            .simplifiedChinese: "上级文件夹",
            .traditionalChinese: "上層檔案夾"
        ],
        "menu.goToFolder": [
            .english: "Go to Folder...",
            .simplifiedChinese: "前往文件夹...",
            .traditionalChinese: "前往檔案夾..."
        ],
        "menu.desktop": [
            .english: "Desktop",
            .simplifiedChinese: "桌面",
            .traditionalChinese: "桌面"
        ],
        "menu.home": [
            .english: "Home",
            .simplifiedChinese: "个人",
            .traditionalChinese: "個人"
        ],
        "menu.documents": [
            .english: "Documents",
            .simplifiedChinese: "文稿",
            .traditionalChinese: "文件"
        ],
        "menu.downloads": [
            .english: "Downloads",
            .simplifiedChinese: "下载",
            .traditionalChinese: "下載"
        ],
        "menu.applications": [
            .english: "Applications",
            .simplifiedChinese: "应用程序",
            .traditionalChinese: "應用程式"
        ],
        "menu.recentFolders": [
            .english: "Recent Folders",
            .simplifiedChinese: "最近使用的文件夹",
            .traditionalChinese: "最近使用的檔案夾"
        ],
        
        // Menu - Window
        "menu.minimize": [
            .english: "Minimize",
            .simplifiedChinese: "最小化",
            .traditionalChinese: "最小化"
        ],
        "menu.zoom": [
            .english: "Zoom",
            .simplifiedChinese: "缩放",
            .traditionalChinese: "縮放"
        ],
        
        // Menu - Help
        "menu.pathpaneHelp": [
            .english: "PathPane Help",
            .simplifiedChinese: "PathPane 帮助",
            .traditionalChinese: "PathPane 輔助說明"
        ],
        
        // Sort Options
        "menu.sortByRelevance": [
            .english: "Relevance",
            .simplifiedChinese: "相关性",
            .traditionalChinese: "相關性"
        ],
        "menu.sortByDateCreated": [
            .english: "Date Created",
            .simplifiedChinese: "创建日期",
            .traditionalChinese: "建立日期"
        ],
        "menu.ascending": [
            .english: "Ascending",
            .simplifiedChinese: "升序",
            .traditionalChinese: "升序"
        ],
        "menu.descending": [
            .english: "Descending",
            .simplifiedChinese: "降序",
            .traditionalChinese: "降序"
        ],
        
        // Toolbar
        "toolbar.sidebar": [
            .english: "Sidebar",
            .simplifiedChinese: "侧边栏",
            .traditionalChinese: "側邊欄"
        ],
        "toolbar.toggleSidebar": [
            .english: "Toggle Sidebar",
            .simplifiedChinese: "切换侧边栏",
            .traditionalChinese: "切換側邊欄"
        ],
        "toolbar.navigation": [
            .english: "Navigation",
            .simplifiedChinese: "导航",
            .traditionalChinese: "導航"
        ],
        "toolbar.viewMode": [
            .english: "View Mode",
            .simplifiedChinese: "显示模式",
            .traditionalChinese: "顯示模式"
        ],
        "toolbar.sort": [
            .english: "Sort",
            .simplifiedChinese: "排序",
            .traditionalChinese: "排序"
        ],
        "toolbar.share": [
            .english: "Share",
            .simplifiedChinese: "分享",
            .traditionalChinese: "分享"
        ],
        "toolbar.actions": [
            .english: "Actions",
            .simplifiedChinese: "操作",
            .traditionalChinese: "操作"
        ],
        "toolbar.search": [
            .english: "Search",
            .simplifiedChinese: "搜索",
            .traditionalChinese: "搜尋"
        ],
        
        // Tag Colors
        "tag.color.red": [
            .english: "Red",
            .simplifiedChinese: "红色",
            .traditionalChinese: "紅色"
        ],
        "tag.color.orange": [
            .english: "Orange",
            .simplifiedChinese: "橙色",
            .traditionalChinese: "橙色"
        ],
        "tag.color.yellow": [
            .english: "Yellow",
            .simplifiedChinese: "黄色",
            .traditionalChinese: "黃色"
        ],
        "tag.color.green": [
            .english: "Green",
            .simplifiedChinese: "绿色",
            .traditionalChinese: "綠色"
        ],
        "tag.color.blue": [
            .english: "Blue",
            .simplifiedChinese: "蓝色",
            .traditionalChinese: "藍色"
        ],
        "tag.color.purple": [
            .english: "Purple",
            .simplifiedChinese: "紫色",
            .traditionalChinese: "紫色"
        ],
        "tag.color.gray": [
            .english: "Gray",
            .simplifiedChinese: "灰色",
            .traditionalChinese: "灰色"
        ],

        // Empty State
        "empty.tag": [
            .english: "No items with tag \"%@\"",
            .simplifiedChinese: "当前颜色tag下无内容",
            .traditionalChinese: "當前顏色tag下無內容"
        ],
        "empty.recents": [
            .english: "No recent items",
            .simplifiedChinese: "暂无最近使用的文件",
            .traditionalChinese: "暫無最近使用的檔案"
        ],
        "empty.folder": [
            .english: "This folder is empty",
            .simplifiedChinese: "当前文件夹为空",
            .traditionalChinese: "當前檔案夾為空"
        ]
    ]
}