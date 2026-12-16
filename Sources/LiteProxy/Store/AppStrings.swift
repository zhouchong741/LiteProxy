import Foundation

enum AppLanguage: String, CaseIterable, Codable {
    case zh = "zh"
    case en = "en"

    var label: String {
        switch self {
        case .zh: return "中文"
        case .en: return "EN"
        }
    }
}

struct AppStrings: Sendable {
    let lang: AppLanguage

    private var zh: Bool { lang == .zh }

    // MARK: - 顶栏与通用
    var windowTitle: String { zh ? "LiteProxy — 轻量抓包工作台" : "LiteProxy — Lightweight Capture" }
    var capturing: String { zh ? "抓包中" : "Capturing" }
    var paused: String { zh ? "已暂停" : "Paused" }
    var clear: String { zh ? "清空" : "Clear" }
    var hideList: String { zh ? "收起" : "Hide" }
    var showList: String { zh ? "展开" : "Show" }
    var searchPlaceholder: String { zh ? "搜索接口、域名或报文..." : "Filter URL, Host, or Body..." }
    var withBody: String { zh ? "含报文" : "Body" }
    var filters: String { zh ? "过滤" : "Filters" }
    var typeFilter: String { zh ? "类型" : "Type" }
    var proxyAndCert: String { zh ? "代理配置" : "Proxy & Cert" }
    var done: String { zh ? "完成" : "Done" }
    var copy: String { zh ? "复制" : "Copy" }
    var copied: String { zh ? "已复制" : "Copied" }
    var add: String { zh ? "添加" : "Add" }
    var remove: String { zh ? "移除" : "Remove" }
    var resetDefault: String { zh ? "恢复默认" : "Reset" }

    // MARK: - 筛选类型
    func filterTitle(_ filter: QuickFilter) -> String {
        switch filter {
        case .all: return zh ? "全部" : "All"
        case .json: return "JSON"
        case .sse: return "SSE"
        case .errors: return zh ? "异常" : "4xx/5xx"
        }
    }

    // MARK: - 列表与列设置
    var colSettings: String { zh ? "列设置" : "Columns" }
    var colsTitle: String { zh ? "自定义显示列" : "Visible Columns" }
    var colsReset: String { zh ? "精简" : "Minimal" }
    var colsAll: String { zh ? "全选" : "All" }
    var autoScroll: String { zh ? "收到新请求时自动滚动" : "Auto-scroll on new traffic" }
    var emptyList: String { zh ? "当前筛选条件下暂无记录" : "No matching sessions" }
    var resetFilters: String { zh ? "重置筛选" : "Reset Filters" }

    func columnTitle(_ col: SessionColumn) -> String {
        switch col {
        case .seq: return zh ? "序号" : "#"
        case .status: return zh ? "状态" : "Status"
        case .method: return zh ? "方法" : "Method"
        case .endpoint: return zh ? "接口路径" : "Endpoint"
        case .time: return zh ? "耗时" : "Time"
        case .host: return zh ? "域名" : "Host"
        case .proto: return zh ? "协议" : "Proto"
        case .type: return zh ? "类型" : "Type"
        case .size: return zh ? "大小" : "Size"
        case .clientIP: return zh ? "来源 IP" : "Client IP"
        }
    }

    // MARK: - 过滤与杂音规则浮层
    var noiseTitle: String { zh ? "域名聚焦与杂音降噪" : "Domain Focus & Noise Rules" }
    var hostFocus: String { zh ? "域名聚焦" : "Focus Host" }
    var allHosts: String { zh ? "全部域名" : "All Hosts" }
    func selectedCount(_ count: Int) -> String { zh ? "已选 \(count) 项" : "\(count) selected" }
    var clearSelection: String { zh ? "清空" : "Clear" }
    var hideTunnels: String { zh ? "隐藏 CONNECT 隧道" : "Hide CONNECT Tunnels" }
    var hideNoise: String { zh ? "隐藏匹配下列规则的杂音请求" : "Hide requests matching noise rules" }
    var noisePlaceholder: String { zh ? "输入路径或域名关键字..." : "Add host or path keyword..." }
    var emptyNoiseRules: String { zh ? "暂无降噪规则" : "No noise rules" }

    // MARK: - 代理配置与证书弹窗
    var setupTitle: String { zh ? "代理配置与手机证书" : "Proxy Setup & Certificate" }
    func proxyListeningBadge(_ port: Int) -> String { zh ? "监听中 :\(port)" : "Listening :\(port)" }
    var proxyStoppedBadge: String { zh ? "已停止" : "Stopped" }
    var proxyAddrLabel: String { zh ? "手机 Wi-Fi 代理" : "Mobile Wi-Fi Proxy" }
    var portLabel: String { zh ? "端口" : "Port" }
    var applyAndRestart: String { zh ? "应用" : "Apply" }
    var stopProxy: String { zh ? "停止" : "Stop" }
    var startProxy: String { zh ? "启动" : "Start" }
    var multiLanIPPrefix: String { zh ? "其他网卡 IP：" : "Other LAN IPs: " }
    var certGuideTitle: String { zh ? "手机安装并信任根证书" : "Mobile Root CA Setup" }
    var certFirstTimeTag: String { zh ? "仅首次需要" : "First time only" }
    var certUrlHint: String {
        zh
            ? "手机连好 Wi-Fi 代理后，扫描左侧二维码或访问 http://mitm.it 下载根证书。"
            : "Connect mobile Wi-Fi proxy first, then scan the QR code or open http://mitm.it."
    }
    var certIOSStepBody: String {
        zh
            ? "Safari 下载描述文件 → 设置「已下载描述文件」安装 → 关于本机 > 证书信任设置开启信任。"
            : "Allow profile in Safari → Settings > Profile Downloaded > Install → About > Certificate Trust Settings."
    }
    var certAndroidStepBody: String {
        zh
            ? "下载 .cer 文件 → 设置 > 安全/加密与凭据 > 安装 CA 证书中导入。"
            : "Download .cer file → Settings > Security / Encryption & credentials > Install CA certificate."
    }
    var exportCert: String { zh ? "导出证书 (.cer)" : "Export CA (.cer)" }
    var revealInFinder: String { zh ? "在 Finder 中显示" : "Reveal in Finder" }
    var scanToDownloadCA: String { zh ? "扫码下载根证书" : "Scan to download CA" }
    var urlCopied: String { zh ? "已复制链接" : "URL Copied" }
    var sendDemo: String { zh ? "发送演示流量" : "Send Demo Traffic" }
    var sendingDemo: String { zh ? "发送中..." : "Sending..." }
    var bypassTitle: String { zh ? "SSL 免解密白名单" : "SSL Bypass Domains" }
    var bypassDesc: String {
        zh
            ? "命中下列域名的请求将走 TCP 透明隧道直连（支持 *.domain.com 通配符），防止证书强校验导致断连。"
            : "Matching hosts bypass HTTPS MITM via transparent TCP tunnel (supports *.domain.com)."
    }
    var bypassPlaceholder: String { zh ? "输入要跳过解密的域名，如 *.wechat.com" : "Enter host to bypass, e.g. *.wechat.com" }
    var emptyBypassList: String { zh ? "暂未配置免解密域名" : "No bypass domains configured" }

    // MARK: - 检查器
    var emptySelection: String { zh ? "选择左侧任意记录查看请求与响应详情" : "Select a session on the left to inspect request and response" }
    var requestTitle: String { zh ? "请求" : "Request" }
    var responseTitle: String { zh ? "响应" : "Response" }
    var reqHeadersTab: String { zh ? "请求头" : "Headers" }
    var resHeadersTab: String { zh ? "响应头" : "Headers" }
    var paramsTab: String { zh ? "参数" : "Params" }
    var reqBodyTab: String { zh ? "请求体" : "Body" }
    var resBodyTab: String { zh ? "响应体" : "Body" }
    var streamTab: String { zh ? "事件流" : "Stream" }
    var rawTab: String { zh ? "原始报文" : "Raw" }
    var inPageSearch: String { zh ? "页内查找..." : "Find in body..." }
    var copyUrl: String { zh ? "复制 URL" : "Copy URL" }
    var copyPath: String { zh ? "路径" : "Path" }
    var clickToCopyRow: String { zh ? "双击字段名或字段值即可自动复制" : "Double-click any key or value to copy" }
    var noReqHeaders: String { zh ? "无请求头" : "No request headers" }
    var noParams: String { zh ? "无 Query 或表单参数" : "No query or form parameters" }
    var noReqBody: String { zh ? "无请求体" : "Empty request body" }
    var waitingResHeaders: String { zh ? "等待响应头..." : "Waiting for response headers..." }
    var requestingUpstream: String { zh ? "正在请求上游..." : "Requesting upstream..." }
    var receivingRes: String { zh ? "正在接收响应..." : "Receiving response..." }
    var emptyResBody: String { zh ? "响应体为空 (0 B)" : "Empty response body (0 B)" }
    func failedMessage(_ err: String) -> String { zh ? "请求失败：\(err)" : "Request failed: \(err)" }

    var tunnelTitle: String { zh ? "SSL 免解密直连隧道" : "SSL Bypass Tunnel" }
    func tunnelDesc(_ host: String) -> String {
        zh
            ? "域名 \(host) 位于免解密白名单中，代理仅透传加密字节流。"
            : "Host \(host) is in the SSL bypass list; encrypted traffic is tunneled directly."
    }

    // MARK: - SSE 检查器
    var sseStreaming: String { zh ? "流式接收中" : "Streaming" }
    var sseEnded: String { zh ? "流式已结束" : "Completed" }
    var sseMergedTitle: String { zh ? "流式拼接内容" : "Merged Stream Output" }
    var ttft: String { zh ? "首字延迟" : "TTFT" }
    var framesUnit: String { zh ? "帧" : "frames" }
    var waitingFirstFrame: String { zh ? "等待首帧数据到达..." : "Waiting for first SSE event..." }
    var noDeltaExtracted: String { zh ? "未检测到可拼接增量文本，请查看下方事件列表。" : "No incremental delta text extracted; inspect event frames below." }
    var noFramesYet: String { zh ? "暂无事件帧" : "No event frames" }

    // MARK: - 右键菜单与底栏
    var ctxCopyUrl: String { zh ? "复制 URL" : "Copy URL" }
    var ctxCopyCurl: String { zh ? "复制 cURL" : "Copy cURL" }
    var ctxCopyResBody: String { zh ? "复制响应体" : "Copy Response Body" }
    func ctxFocusHost(_ host: String) -> String { zh ? "仅看域名 \(host)" : "Focus \(host)" }
    func ctxMutePath(_ path: String) -> String { zh ? "屏蔽路径 \(path)" : "Mute path \(path)" }
    func ctxMuteHost(_ host: String) -> String { zh ? "屏蔽域名 \(host)" : "Mute host \(host)" }
    func ctxBypassHost(_ host: String) -> String { zh ? "跳过 HTTPS 解密 (\(host))" : "Bypass SSL (\(host))" }

    func footerStatus(running: Bool, port: Int, errorMessage: String?) -> String {
        if let errorMessage { return errorMessage }
        return zh
            ? "\(running ? "监听中" : "已停止") 0.0.0.0:\(String(port)) · HTTPS 解密已开启"
            : "\(running ? "Listening" : "Stopped") 0.0.0.0:\(String(port)) · HTTPS MITM Active"
    }

    func footerCount(shown: Int, total: Int) -> String {
        zh ? "显示 \(String(shown)) / 共 \(String(total)) 条" : "Showing \(String(shown)) of \(String(total))"
    }
}
