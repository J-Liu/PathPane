// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Keyboard Search Handler

/// Handles keyboard-based file search and navigation.
/// Supports single/multi-character search with Chinese pinyin matching.
@MainActor
class KeyboardSearchHandler {

    // MARK: - Properties

    /// Current search string (max 3 characters)
    private var searchString: String = ""

    /// Time of last keypress
    private var lastKeypressTime: Date?

    /// Timeout for multi-character input (seconds)
    private let inputTimeout: TimeInterval = 0.5

    /// Whether search is active
    private(set) var isActive: Bool = false

    // MARK: - Callbacks

    /// Called to get the current file list
    var itemsProvider: (() -> [FileItem])?

    /// Called to get the currently selected index (-1 if none)
    var selectedIndexProvider: (() -> Int)?

    /// Called to select and scroll to an item at index
    var selectHandler: ((Int) -> Void)?

    // MARK: - Public Methods

    /// Handle a key event
    /// - Parameter characters: The characters from the key event
    /// - Returns: True if the key was handled
    func handleKey(characters: String) -> Bool {
        guard let char = characters.first else { return false }

        // Get current time
        let now = Date()

        // Check if we should reset the search string
        if let lastTime = lastKeypressTime {
            if now.timeIntervalSince(lastTime) > inputTimeout {
                searchString = ""
            }
        }

        let isRepeatedSameChar = searchString.count == 1 && searchString == String(char).lowercased()

        // If pressing same character repeatedly within timeout, don't extend the string
        // Instead, trigger "next match" navigation
        if !isRepeatedSameChar {
            // Reset if already at max length
            if searchString.count >= 3 {
                searchString = ""
            }
            // Add character to search string
            searchString.append(char)
        }

        lastKeypressTime = now
        isActive = true

        // Navigate to matching item
        navigateToMatch(searchString: searchString, repeated: isRepeatedSameChar)

        return true
    }

    /// Reset the search state
    func reset() {
        searchString = ""
        lastKeypressTime = nil
        isActive = false
    }

    // MARK: - Navigation

    private func navigateToMatch(searchString: String, repeated: Bool) {
        guard let items = itemsProvider?(), !items.isEmpty else { return }

        let searchPrefix = Self.effectiveSearchPrefix(searchString, maxLength: searchString.count)

        // Find matching items
        var matchingIndices: [Int] = []
        for (index, item) in items.enumerated() {
            let itemPrefix = Self.effectiveSearchPrefix(item.name, maxLength: searchString.count)
            if itemPrefix.hasPrefix(searchPrefix) {
                matchingIndices.append(index)
            }
        }

        guard !matchingIndices.isEmpty else { return }

        let currentIndex = selectedIndexProvider?() ?? -1

        // If repeated search (single character pressed again), go to next match
        let targetIndex: Int
        if repeated && matchingIndices.count > 1 {
            if let nextIndex = matchingIndices.first(where: { $0 > currentIndex }) {
                targetIndex = nextIndex
            } else {
                // Wrap around to first match
                targetIndex = matchingIndices[0]
            }
        } else {
            // Find first match at or after current selection
            if let matchIndex = matchingIndices.first(where: { $0 >= currentIndex }) {
                targetIndex = matchIndex
            } else {
                targetIndex = matchingIndices[0]
            }
        }

        selectHandler?(targetIndex)
    }

    /// Get the effective search prefix from a string
    /// Skips leading special characters and converts Chinese to pinyin
    static func effectiveSearchPrefix(_ string: String, maxLength: Int = 3) -> String {
        var result = ""
        var foundValid = false

        for char in string {
            if result.count >= maxLength {
                break
            }

            // Check if character is valid for search
            if isValidSearchChar(char) {
                foundValid = true
                let pinyin = pinyinForChar(char)
                result.append(pinyin)
            } else if !foundValid {
                // Skip special characters at the beginning
                continue
            } else {
                // After finding valid chars, include the char as-is
                result.append(char.lowercased())
            }
        }

        return result.lowercased()
    }

    /// Check if a character is valid for search
    static func isValidSearchChar(_ char: Character) -> Bool {
        // Letters and numbers are valid
        if char.isLetter || char.isNumber {
            return true
        }
        // Chinese characters are valid
        if char.isChineseCharacter {
            return true
        }
        // Special characters are not valid
        return false
    }

    /// Get pinyin for a character (returns the character itself if not Chinese)
    static func pinyinForChar(_ char: Character) -> String {
        if char.isChineseCharacter {
            return pinyinInitial(for: char)
        }
        return String(char).lowercased()
    }

    /// Get pinyin initial for a Chinese character
    static func pinyinInitial(for char: Character) -> String {
        // Common Chinese character to pinyin initial mapping
        let pinyinMap: [Character: String] = [
            // A
            "阿": "a", "啊": "a", "安": "a", "爱": "a", "艾": "a",
            // B
            "八": "b", "吧": "b", "百": "b", "北": "b", "本": "b", "边": "b", "变": "b", "表": "b", "别": "b", "不": "b", "部": "b", "并": "b", "包": "b", "报": "b", "半": "b", "办": "b", "版": "b", "被": "b", "比": "b", "必": "b", "标": "b",
            // C
            "才": "c", "次": "c", "从": "c", "出": "c", "处": "c", "此": "c", "车": "c", "成": "c", "城": "c", "程": "c", "吃": "c", "传": "c", "存": "c", "错": "c", "草": "c", "册": "c", "测": "c", "层": "c", "插": "c", "查": "c", "差": "c", "常": "c", "场": "c", "长": "c", "厂": "c", "超": "c", "朝": "c", "操": "c", "窗": "c", "创": "c", "春": "c", "纯": "c", "词": "c", "辞": "c", "次": "c", "促": "c", "村": "c", "寸": "c",
            // D
            "大": "d", "的": "d", "地": "d", "得": "d", "到": "d", "都": "d", "对": "d", "多": "d", "点": "d", "电": "d", "当": "d", "等": "d", "道": "d", "定": "d", "动": "d", "东": "d", "读": "d", "度": "d", "短": "d", "打": "d", "低": "d", "底": "d", "弟": "d", "第": "d", "地": "d", "帝": "d", "顶": "d", "订": "d", "丢": "d", "冬": "d", "懂": "d", "洞": "d", "都": "d", "斗": "d", "豆": "d", "顿": "d", "断": "d", "段": "d", "堆": "d", "队": "d", "对": "d", "顿": "d", "盾": "d", "多": "d", "夺": "d", "朵": "d",
            // E
            "而": "e", "二": "e",
            // F
            "发": "f", "法": "f", "反": "f", "分": "f", "风": "f", "否": "f", "夫": "f", "服": "f", "福": "f", "复": "f", "父": "f", "负": "f", "副": "f", "富": "f", "范": "f", "饭": "f", "犯": "f", "方": "f", "房": "f", "访": "f", "放": "f", "飞": "f", "非": "f", "费": "f", "废": "f", "丰": "f", "封": "f", "峰": "f", "蜂": "f", "佛": "f", "扶": "f", "服": "f", "浮": "f", "符": "f", "幅": "f", "福": "f", "辐": "f", "抚": "f", "府": "f", "俯": "f", "辅": "f", "腐": "f", "付": "f", "父": "f", "负": "f", "附": "f", "复": "f", "赴": "f", "副": "f", "傅": "f", "富": "f", "赋": "f",
            // G
            "个": "g", "过": "g", "给": "g", "高": "g", "各": "g", "工": "g", "公": "g", "功": "g", "共": "g", "关": "g", "光": "g", "广": "g", "规": "g", "国": "g", "果": "g", "改": "g", "盖": "g", "概": "g", "干": "g", "甘": "g", "感": "g", "敢": "g", "刚": "g", "岗": "g", "港": "g", "高": "g", "告": "g", "哥": "g", "歌": "g", "格": "g", "革": "g", "隔": "g", "个": "g", "各": "g", "根": "g", "跟": "g", "更": "g", "工": "g", "弓": "g", "公": "g", "功": "g", "攻": "g", "供": "g", "宫": "g", "恭": "g", "共": "g", "贡": "g", "钩": "g", "狗": "g", "构": "g", "够": "g", "购": "g", "估": "g", "孤": "g", "姑": "g", "古": "g", "谷": "g", "股": "g", "骨": "g", "固": "g", "故": "g", "顾": "g", "瓜": "g", "挂": "g", "关": "g", "观": "g", "官": "g", "冠": "g", "馆": "g", "管": "g", "贯": "g", "惯": "g", "灌": "g", "光": "g", "广": "g", "归": "g", "规": "g", "硅": "g", "轨": "g", "鬼": "g", "贵": "g", "桂": "g", "跪": "g", "滚": "g", "棍": "g", "国": "g", "果": "g", "裹": "g", "过": "g",
            // H
            "和": "h", "会": "h", "好": "h", "还": "h", "回": "h", "话": "h", "很": "h", "后": "h", "何": "h", "合": "h", "海": "h", "红": "h", "华": "h", "化": "h", "花": "h", "画": "h", "划": "h", "欢": "h", "换": "h", "环": "h", "黄": "h", "灰": "h", "婚": "h", "火": "h", "或": "h", "活": "h", "孩": "h", "害": "h", "寒": "h", "汉": "h", "汗": "h", "航": "h", "行": "h", "号": "h", "豪": "h", "好": "h", "河": "h", "荷": "h", "核": "h", "贺": "h", "黑": "h", "痕": "h", "很": "h", "恨": "h", "恒": "h", "横": "h", "衡": "h", "轰": "h", "洪": "h", "鸿": "h", "厚": "h", "候": "h", "后": "h", "呼": "h", "乎": "h", "忽": "h", "湖": "h", "虎": "h", "户": "h", "护": "h", "互": "h", "花": "h", "华": "h", "滑": "h", "化": "h", "划": "h", "画": "h", "话": "h", "怀": "h", "坏": "h", "欢": "h", "环": "h", "缓": "h", "幻": "h", "换": "h", "唤": "h", "患": "h", "荒": "h", "慌": "h", "皇": "h", "黄": "h", "煌": "h", "灰": "h", "挥": "h", "辉": "h", "徽": "h", "回": "h", "会": "h", "汇": "h", "绘": "h", "魂": "h", "浑": "h", "混": "h", "婚": "h", "活": "h", "火": "h", "获": "h", "或": "h", "货": "h", "祸": "h",
            // J
            "就": "j", "几": "j", "家": "j", "间": "j", "见": "j", "件": "j", "教": "j", "叫": "j", "结": "j", "解": "j", "进": "j", "经": "j", "觉": "j", "机": "j", "级": "j", "计": "j", "记": "j", "技": "j", "加": "j", "假": "j", "价": "j", "架": "j", "坚": "j", "艰": "j", "检": "j", "简": "j", "减": "j", "建": "j", "健": "j", "江": "j", "将": "j", "讲": "j", "降": "j", "交": "j", "焦": "j", "角": "j", "脚": "j", "接": "j", "街": "j", "节": "j", "洁": "j", "姐": "j", "界": "j", "借": "j", "紧": "j", "金": "j", "仅": "j", "尽": "j", "进": "j", "近": "j", "京": "j", "经": "j", "精": "j", "警": "j", "景": "j", "静": "j", "敬": "j", "境": "j", "旧": "j", "就": "j", "居": "j", "局": "j", "举": "j", "巨": "j", "具": "j", "据": "j", "距": "j", "卷": "j", "决": "j", "绝": "j", "觉": "j", "军": "j", "君": "j", "俊": "j",
            // K
            "可": "k", "开": "k", "看": "k", "科": "k", "客": "k", "空": "k", "口": "k", "块": "k", "快": "k", "卡": "k", "刊": "k", "堪": "k", "砍": "k", "康": "k", "扛": "k", "抗": "k", "考": "k", "烤": "k", "靠": "k", "科": "k", "棵": "k", "颗": "k", "壳": "k", "咳": "k", "可": "k", "渴": "k", "克": "k", "刻": "k", "客": "k", "课": "k", "肯": "k", "恳": "k", "坑": "k", "空": "k", "孔": "k", "控": "k", "口": "k", "扣": "k", "苦": "k", "库": "k", "裤": "k", "酷": "k", "夸": "k", "跨": "k", "块": "k", "快": "k", "宽": "k", "款": "k", "筐": "k", "况": "k", "矿": "k", "亏": "k", "困": "k", "扩": "k", "阔": "k",
            // L
            "了": "l", "来": "l", "老": "l", "里": "l", "离": "l", "力": "l", "立": "l", "利": "l", "两": "l", "路": "l", "论": "l", "落": "l", "拉": "l", "啦": "l", "兰": "l", "蓝": "l", "览": "l", "懒": "l", "烂": "l", "浪": "l", "劳": "l", "乐": "l", "勒": "l", "雷": "l", "垒": "l", "累": "l", "冷": "l", "梨": "l", "礼": "l", "李": "l", "理": "l", "里": "l", "历": "l", "立": "l", "利": "l", "力": "l", "励": "l", "例": "l", "连": "l", "联": "l", "练": "l", "脸": "l", "良": "l", "凉": "l", "梁": "l", "量": "l", "两": "l", "亮": "l", "辆": "l", "聊": "l", "料": "l", "列": "l", "烈": "l", "猎": "l", "邻": "l", "林": "l", "临": "l", "灵": "l", "刘": "l", "流": "l", "留": "l", "六": "l", "龙": "l", "隆": "l", "楼": "l", "录": "l", "路": "l", "陆": "l", "旅": "l", "律": "l", "虑": "l", "绿": "l", "乱": "l", "略": "l", "论": "l", "罗": "l", "落": "l",
            // M
            "们": "m", "没": "m", "么": "m", "美": "m", "名": "m", "面": "m", "民": "m", "明": "m", "马": "m", "码": "m", "妈": "m", "麻": "m", "麦": "m", "卖": "m", "满": "m", "慢": "m", "忙": "m", "毛": "m", "猫": "m", "贸": "m", "么": "m", "梅": "m", "媒": "m", "每": "m", "美": "m", "妹": "m", "门": "m", "们": "m", "蒙": "m", "盟": "m", "猛": "m", "米": "m", "密": "m", "蜜": "m", "棉": "m", "免": "m", "面": "m", "描": "m", "秒": "m", "妙": "m", "民": "m", "名": "m", "明": "m", "命": "m", "模": "m", "磨": "m", "末": "m", "莫": "m", "墨": "m", "默": "m", "谋": "m", "母": "m", "木": "m", "目": "m", "牧": "m", "幕": "m", "慕": "m", "暮": "m",
            // N
            "你": "n", "那": "n", "呢": "n", "能": "n", "年": "n", "难": "n", "内": "n", "南": "n", "拿": "n", "哪": "n", "纳": "n", "乃": "n", "奶": "n", "耐": "n", "南": "n", "男": "n", "难": "n", "囊": "n", "脑": "n", "恼": "n", "闹": "n", "呢": "n", "内": "n", "嫩": "n", "能": "n", "尼": "n", "泥": "n", "你": "n", "逆": "n", "年": "n", "念": "n", "娘": "n", "鸟": "n", "尿": "n", "牛": "n", "扭": "n", "纽": "n", "农": "n", "浓": "n", "弄": "n", "努": "n", "怒": "n", "女": "n", "暖": "n", "诺": "n",
            // O
            "哦": "o", "欧": "o", "偶": "o",
            // P
            "怕": "p", "平": "p", "排": "p", "旁": "p", "跑": "p", "朋": "p", "片": "p", "品": "p", "盘": "p", "判": "p", "盼": "p", "庞": "p", "胖": "p", "抛": "p", "炮": "p", "陪": "p", "配": "p", "喷": "p", "朋": "p", "棚": "p", "批": "p", "皮": "p", "疲": "p", "啤": "p", "匹": "p", "片": "p", "偏": "p", "便": "p", "漂": "p", "飘": "p", "票": "p", "拼": "p", "频": "p", "品": "p", "平": "p", "凭": "p", "评": "p", "屏": "p", "瓶": "p", "婆": "p", "破": "p", "迫": "p", "普": "p",
            // Q
            "去": "q", "前": "q", "亲": "q", "钱": "q", "全": "q", "期": "q", "气": "q", "起": "q", "七": "q", "其": "q", "奇": "q", "清": "q", "情": "q", "请": "q", "秋": "q", "球": "q", "区": "q", "曲": "q", "取": "q", "权": "q", "确": "q", "却": "q", "缺": "q", "齐": "q", "旗": "q", "祈": "q", "企": "q", "启": "q", "千": "q", "签": "q", "迁": "q", "牵": "q", "铅": "q", "谦": "q", "签": "q", "千": "q", "前": "q", "钱": "q", "浅": "q", "遣": "q", "枪": "q", "腔": "q", "墙": "q", "抢": "q", "强": "q", "桥": "q", "瞧": "q", "巧": "q", "俏": "q", "切": "q", "茄": "q", "且": "q", "亲": "q", "勤": "q", "青": "q", "轻": "q", "倾": "q", "清": "q", "情": "q", "晴": "q", "请": "q", "庆": "q", "穷": "q", "求": "q", "球": "q", "区": "q", "曲": "q", "取": "q", "去": "q", "趣": "q", "全": "q", "权": "q", "泉": "q", "拳": "q", "犬": "q", "劝": "q", "确": "q", "群": "q",
            // R
            "人": "r", "日": "r", "让": "r", "然": "r", "热": "r", "入": "r", "任": "r", "仍": "r", "容": "r", "肉": "r", "如": "r", "若": "r", "弱": "r", "然": "r", "燃": "r", "染": "r", "让": "r", "饶": "r", "扰": "r", "绕": "r", "惹": "r", "热": "r", "人": "r", "仁": "r", "任": "r", "忍": "r", "认": "r", "刃": "r", "仍": "r", "扔": "r", "日": "r", "荣": "r", "容": "r", "绒": "r", "融": "r", "柔": "r", "肉": "r", "如": "r", "乳": "r", "入": "r", "软": "r", "瑞": "r", "锐": "r", "润": "r", "若": "r", "弱": "r",
            // S
            "是": "s", "上": "s", "说": "s", "生": "s", "时": "s", "所": "s", "十": "s", "事": "s", "色": "s", "三": "s", "山": "s", "少": "s", "双": "s", "手": "s", "书": "s", "水": "s", "思": "s", "死": "s", "四": "s", "送": "s", "算": "s", "虽": "s", "随": "s", "岁": "s", "损": "s", "孙": "s", "杀": "s", "沙": "s", "傻": "s", "筛": "s", "晒": "s", "山": "s", "删": "s", "闪": "s", "善": "s", "伤": "s", "商": "s", "上": "s", "尚": "s", "烧": "s", "稍": "s", "勺": "s", "少": "s", "绍": "s", "设": "s", "社": "s", "射": "s", "涉": "s", "申": "s", "伸": "s", "身": "s", "深": "s", "神": "s", "审": "s", "甚": "s", "升": "s", "生": "s", "声": "s", "胜": "s", "省": "s", "圣": "s", "失": "s", "师": "s", "诗": "s", "施": "s", "湿": "s", "十": "s", "时": "s", "识": "s", "实": "s", "食": "s", "史": "s", "使": "s", "始": "s", "示": "s", "世": "s", "市": "s", "式": "s", "事": "s", "侍": "s", "势": "s", "视": "s", "试": "s", "室": "s", "是": "s", "适": "s", "逝": "s", "释": "s", "收": "s", "手": "s", "守": "s", "首": "s", "受": "s", "瘦": "s", "书": "s", "叔": "s", "舒": "s", "输": "s", "熟": "s", "数": "s", "属": "s", "术": "s", "树": "s", "束": "s", "述": "s", "刷": "s", "衰": "s", "摔": "s", "甩": "s", "帅": "s", "双": "s", "爽": "s", "谁": "s", "水": "s", "税": "s", "睡": "s", "顺": "s", "瞬": "s", "说": "s", "烁": "s", "丝": "s", "司": "s", "私": "s", "思": "s", "斯": "s", "撕": "s", "死": "s", "四": "s", "似": "s", "寺": "s", "松": "s", "送": "s", "颂": "s", "诵": "s", "搜": "s", "艘": "s", "苏": "s", "俗": "s", "素": "s", "速": "s", "宿": "s", "诉": "s", "肃": "s", "算": "s", "虽": "s", "随": "s", "岁": "s", "碎": "s", "损": "s", "缩": "s", "所": "s", "索": "s", "锁": "s",
            // T
            "他": "t", "她": "t", "它": "t", "天": "t", "听": "t", "通": "t", "头": "t", "同": "t", "太": "t", "台": "t", "谈": "t", "特": "t", "题": "t", "提": "t", "体": "t", "天": "t", "条": "t", "铁": "t", "停": "t", "庭": "t", "推": "t", "脱": "t", "塔": "t", "踏": "t", "胎": "t", "台": "t", "太": "t", "态": "t", "贪": "t", "摊": "t", "滩": "t", "坛": "t", "谈": "t", "坦": "t", "毯": "t", "叹": "t", "探": "t", "汤": "t", "塘": "t", "堂": "t", "逃": "t", "桃": "t", "陶": "t", "套": "t", "特": "t", "疼": "t", "梯": "t", "踢": "t", "提": "t", "题": "t", "体": "t", "替": "t", "天": "t", "添": "t", "田": "t", "甜": "t", "填": "t", "挑": "t", "条": "t", "跳": "t", "贴": "t", "铁": "t", "帖": "t", "厅": "t", "听": "t", "停": "t", "庭": "t", "挺": "t", "通": "t", "同": "t", "童": "t", "统": "t", "桶": "t", "痛": "t", "偷": "t", "头": "t", "投": "t", "透": "t", "秃": "t", "突": "t", "图": "t", "途": "t", "土": "t", "吐": "t", "团": "t", "推": "t", "腿": "t", "退": "t", "吞": "t", "拖": "t", "脱": "t", "妥": "t",
            // W
            "我": "w", "为": "w", "无": "w", "外": "w", "完": "w", "万": "w", "往": "w", "网": "w", "问": "w", "文": "w", "王": "w", "五": "w", "武": "w", "物": "w", "瓦": "w", "袜": "w", "歪": "w", "外": "w", "碗": "w", "万": "w", "亡": "w", "王": "w", "网": "w", "往": "w", "旺": "w", "忘": "w", "妄": "w", "威": "w", "微": "w", "危": "w", "围": "w", "唯": "w", "维": "w", "伟": "w", "尾": "w", "委": "w", "未": "w", "味": "w", "畏": "w", "胃": "w", "喂": "w", "纹": "w", "文": "w", "闻": "w", "稳": "w", "问": "w", "翁": "w", "窝": "w", "我": "w", "卧": "w", "握": "w", "乌": "w", "污": "w", "呜": "w", "屋": "w", "无": "w", "五": "w", "午": "w", "舞": "w", "务": "w", "物": "w", "误": "w", "悟": "w", "雾": "w",
            // X
            "下": "x", "小": "x", "些": "x", "新": "x", "心": "x", "行": "x", "学": "x", "许": "x", "西": "x", "系": "x", "先": "x", "显": "x", "相": "x", "向": "x", "象": "x", "想": "x", "像": "x", "消": "x", "笑": "x", "写": "x", "谢": "x", "欣": "x", "信": "x", "星": "x", "兴": "x", "修": "x", "需": "x", "许": "x", "选": "x", "雪": "x", "希": "x", "昔": "x", "析": "x", "西": "x", "吸": "x", "牺": "x", "息": "x", "悉": "x", "惜": "x", "稀": "x", "溪": "x", "熙": "x", "嘻": "x", "席": "x", "洗": "x", "系": "x", "戏": "x", "细": "x", "虾": "x", "瞎": "x", "匣": "x", "霞": "x", "下": "x", "夏": "x", "仙": "x", "先": "x", "鲜": "x", "闲": "x", "弦": "x", "贤": "x", "咸": "x", "衔": "x", "嫌": "x", "显": "x", "险": "x", "县": "x", "现": "x", "线": "x", "限": "x", "宪": "x", "陷": "x", "馅": "x", "羡": "x", "乡": "x", "相": "x", "香": "x", "箱": "x", "祥": "x", "详": "x", "想": "x", "向": "x", "象": "x", "像": "x", "消": "x", "销": "x", "小": "x", "晓": "x", "孝": "x", "效": "x", "笑": "x", "些": "x", "歇": "x", "协": "x", "携": "x", "鞋": "x", "写": "x", "卸": "x", "谢": "x", "心": "x", "新": "x", "欣": "x", "辛": "x", "薪": "x", "信": "x", "星": "x", "猩": "x", "刑": "x", "行": "x", "形": "x", "型": "x", "醒": "x", "杏": "x", "姓": "x", "幸": "x", "性": "x", "胸": "x", "雄": "x", "熊": "x", "修": "x", "羞": "x", "朽": "x", "秀": "x", "绣": "x", "袖": "x", "须": "x", "虚": "x", "需": "x", "许": "x", "续": "x", "轩": "x", "宣": "x", "悬": "x", "选": "x", "渲": "x", "学": "x", "雪": "x", "血": "x", "寻": "x", "巡": "x", "询": "x", "循": "x", "训": "x", "讯": "x", "迅": "x",
            // Y
            "一": "y", "也": "y", "有": "y", "要": "y", "以": "y", "又": "y", "于": "y", "与": "y", "月": "y", "音": "y", "应": "y", "由": "y", "员": "y", "原": "y", "元": "y", "远": "y", "院": "y", "约": "y", "已": "y", "意": "y", "艺": "y", "易": "y", "议": "y", "验": "y", "羊": "y", "阳": "y", "洋": "y", "样": "y", "药": "y", "爷": "y", "业": "y", "叶": "y", "页": "y", "夜": "y", "衣": "y", "依": "y", "医": "y", "仪": "y", "宜": "y", "姨": "y", "移": "y", "遗": "y", "疑": "y", "乙": "y", "已": "y", "以": "y", "艺": "y", "忆": "y", "易": "y", "译": "y", "异": "y", "义": "y", "议": "y", "益": "y", "意": "y", "溢": "y", "毅": "y", "翼": "y", "因": "y", "阴": "y", "音": "y", "引": "y", "饮": "y", "隐": "y", "印": "y", "英": "y", "樱": "y", "鹰": "y", "迎": "y", "赢": "y", "营": "y", "影": "y", "映": "y", "硬": "y", "庸": "y", "永": "y", "泳": "y", "勇": "y", "涌": "y", "用": "y", "优": "y", "忧": "y", "幽": "y", "悠": "y", "尤": "y", "由": "y", "油": "y", "游": "y", "友": "y", "有": "y", "又": "y", "右": "y", "幼": "y", "诱": "y", "于": "y", "余": "y", "鱼": "y", "娱": "y", "渔": "y", "愚": "y", "与": "y", "予": "y", "宇": "y", "羽": "y", "雨": "y", "语": "y", "玉": "y", "育": "y", "郁": "y", "浴": "y", "预": "y", "域": "y", "欲": "y", "遇": "y", "喻": "y", "御": "y", "寓": "y", "裕": "y", "愈": "y", "誉": "y", "月": "y", "阅": "y", "悦": "y", "跃": "y", "越": "y", "云": "y", "匀": "y", "允": "y", "孕": "y", "运": "y", "韵": "y",
            // Z
            "在": "z", "中": "z", "着": "z", "这": "z", "之": "z", "作": "z", "子": "z", "自": "z", "最": "z", "怎": "z", "真": "z", "正": "z", "知": "z", "直": "z", "只": "z", "志": "z", "制": "z", "治": "z", "重": "z", "众": "z", "主": "z", "专": "z", "转": "z", "准": "z", "资": "z", "字": "z", "走": "z", "族": "z", "组": "z", "嘴": "z", "左": "z", "昨": "z", "杂": "z", "灾": "z", "栽": "z", "宰": "z", "载": "z", "再": "z", "在": "z", "咱": "z", "赞": "z", "脏": "z", "葬": "z", "遭": "z", "早": "z", "澡": "z", "灶": "z", "造": "z", "燥": "z", "责": "z", "则": "z", "泽": "z", "贼": "z", "怎": "z", "增": "z", "赠": "z", "扎": "z", "眨": "z", "炸": "z", "摘": "z", "窄": "z", "债": "z", "寨": "z", "占": "z", "战": "z", "站": "z", "绽": "z", "张": "z", "章": "z", "掌": "z", "丈": "z", "账": "z", "仗": "z", "胀": "z", "障": "z", "招": "z", "找": "z", "照": "z", "罩": "z", "兆": "z", "遮": "z", "折": "z", "哲": "z", "者": "z", "这": "z", "针": "z", "侦": "z", "珍": "z", "真": "z", "诊": "z", "枕": "z", "阵": "z", "振": "z", "震": "z", "争": "z", "征": "z", "挣": "z", "睁": "z", "蒸": "z", "拯": "z", "正": "z", "证": "z", "郑": "z", "政": "z", "挣": "z", "之": "z", "支": "z", "汁": "z", "芝": "z", "枝": "z", "知": "z", "肢": "z", "脂": "z", "蜘": "z", "执": "z", "侄": "z", "直": "z", "植": "z", "殖": "z", "值": "z", "职": "z", "止": "z", "只": "z", "旨": "z", "址": "z", "纸": "z", "指": "z", "至": "z", "志": "z", "帜": "z", "治": "z", "质": "z", "秩": "z", "致": "z", "智": "z", "置": "z", "中": "z", "忠": "z", "终": "z", "钟": "z", "肿": "z", "种": "z", "仲": "z", "众": "z", "重": "z", "舟": "z", "州": "z", "洲": "z", "周": "z", "粥": "z", "轴": "z", "肘": "z", "帚": "z", "咒": "z", "皱": "z", "宙": "z", "昼": "z", "骤": "z", "朱": "z", "珠": "z", "株": "z", "诸": "z", "猪": "z", "蛛": "z", "竹": "z", "主": "z", "属": "z", "煮": "z", "嘱": "z", "住": "z", "助": "z", "注": "z", "驻": "z", "祝": "z", "著": "z", "筑": "z", "抓": "z", "专": "z", "砖": "z", "转": "z", "赚": "z", "庄": "z", "装": "z", "妆": "z", "壮": "z", "状": "z", "撞": "z", "追": "z", "准": "z", "捉": "z", "卓": "z", "桌": "z", "浊": "z", "资": "z", "姿": "z", "滋": "z", "子": "z", "紫": "z", "字": "z", "自": "z", "宗": "z", "综": "z", "棕": "z", "踪": "z", "宗": "z", "租": "z", "足": "z", "族": "z", "阻": "z", "组": "z", "祖": "z", "钻": "z", "嘴": "z", "最": "z", "罪": "z", "醉": "z", "尊": "z", "遵": "z", "昨": "z", "左": "z", "佐": "z", "作": "z", "坐": "z", "座": "z", "做": "z"
        ]

        if let pinyin = pinyinMap[char] {
            return pinyin
        }

        // For unlisted Chinese characters, use a simple heuristic based on Unicode
        // This is a fallback and may not be accurate for all characters
        return "z"
    }
}

// MARK: - Character Extension

extension Character {
    /// Check if the character is a Chinese character
    var isChineseCharacter: Bool {
        // CJK Unified Ideographs range: U+4E00 to U+9FFF
        // CJK Unified Ideographs Extension A: U+3400 to U+4DBF
        // CJK Unified Ideographs Extension B-F are in supplementary planes
        let scalarValue = self.unicodeScalars.first?.value ?? 0
        return (scalarValue >= 0x4E00 && scalarValue <= 0x9FFF) ||
               (scalarValue >= 0x3400 && scalarValue <= 0x4DBF)
    }
}