import Foundation
import EventKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif

@MainActor final class PhoneBridge {
    private let events = EKEventStore()
    func authorize(_ capability: PhoneCapability) async throws {
        switch capability {
        case .calendar: guard try await events.requestFullAccessToEvents() else { throw APIError.message("未获日历权限，请在系统设置中允许") }
        case .reminders: guard try await events.requestFullAccessToReminders() else { throw APIError.message("未获提醒事项权限，请在系统设置中允许") }
        case .browser, .shortcuts: break
        }
    }
    func execute(_ approval: PendingApproval) async throws -> String {
        switch approval.action {
        case "phone_calendar":
            guard try await events.requestFullAccessToEvents() else { throw APIError.message("未获日历权限") }
            let start = Date(), end = Calendar.current.date(byAdding: .day, value: 7, to: Date())!
            let matches = events.events(matching: events.predicateForEvents(withStart: start, end: end, calendars: nil))
            let iso = ISO8601DateFormatter()
            let rows = matches.prefix(80).map { ["title": $0.title ?? "未命名", "start": iso.string(from: $0.startDate), "end": iso.string(from: $0.endDate)] }
            return String(data: try JSONEncoder().encode(rows), encoding: .utf8)!
        case "phone_reminder":
            guard try await events.requestFullAccessToReminders() else { throw APIError.message("未获提醒事项权限") }
            let reminder = EKReminder(eventStore: events)
            reminder.title = approval.args["title"]?.display ?? ""
            guard !reminder.title.isEmpty else { throw APIError.message("提醒标题不能为空") }
            guard let calendar = events.defaultCalendarForNewReminders() else { throw APIError.message("没有可写入的提醒事项列表") }
            reminder.calendar = calendar
            if let due = approval.args["due"]?.display {
                guard let date = ISO8601DateFormatter().date(from: due) else { throw APIError.message("提醒日期格式无效") }
                reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .timeZone], from: date)
            }
            try events.save(reminder, commit: true)
            return "已创建提醒：\(reminder.title ?? "")"
        case "phone_open_url":
            guard let text = approval.args["url"]?.display, let url = URL(string: text), url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else { throw APIError.message("只允许打开 HTTPS 网页") }
            #if os(iOS)
            let opened = await UIApplication.shared.open(url)
            #else
            let opened = NSWorkspace.shared.open(url)
            #endif
            guard opened else { throw APIError.message("无法打开网页") }
            return "已请求系统浏览器打开网页；尚未验证网页内容。"
        case "phone_shortcut":
            guard let name = approval.args["name"]?.display, !name.isEmpty else { throw APIError.message("缺少快捷指令名称") }
            #if os(iOS)
            var components = URLComponents(); components.scheme = "shortcuts"; components.host = "run-shortcut"
            components.queryItems = [URLQueryItem(name: "name", value: name)]
            if let input = approval.args["input"]?.display { components.queryItems! += [URLQueryItem(name: "input", value: "text"), URLQueryItem(name: "text", value: input)] }
            guard let url = components.url, await UIApplication.shared.open(url) else { throw APIError.message("无法打开快捷指令 App") }
            return "系统已接受快捷指令启动请求：\(name)。尚未验证指令完成或下游 App 操作结果。"
            #else
            throw APIError.message("手机快捷指令仅支持 iOS 客户端")
            #endif
        default: throw APIError.message("暂不支持此手机操作")
        }
    }
}
