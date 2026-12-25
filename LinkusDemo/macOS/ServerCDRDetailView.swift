//
//  ServerCDRDetailView.swift
//  LinkusDemo (macOS)
//
//  服务端话单详情页：纯展示（呼叫信息/队列信息/调试信息）+ Call Back。
//  行为对齐 iOS CDRDetailViewController.m。
//

import SwiftUI

struct ServerCDRDetailView: View {
    let record: YLSServerHistory

    /// 状态文案（对齐 CDRDetailViewController.m:106-116）
    private var statusText: String {
        switch record.status {
        case .answer:  return "已接听"
        case .missed:  return "未接"
        case .callOut: return "已拨出"
        default:       return ""
        }
    }

    /// 头部主名：contact_name 优先空回落号码（对齐 :229-244）
    private var displayName: String {
        if let name = record.name, !name.isEmpty { return name }
        return record.number ?? "-"
    }

    private static let missedRed = Color(red: 0xF6 / 255.0, green: 0x3B / 255.0, blue: 0x3B / 255.0)

    /// mm:ss（对齐 formatDuration :269-275，负数归 0）
    private func formatDuration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02ld:%02ld", s / 60, s % 60)
    }

    /// 时间：date + time 直拼（对齐 :152-156）
    private var timeText: String {
        var parts = [String]()
        if let d = record.date, !d.isEmpty { parts.append(d) }
        if let t = record.time, !t.isEmpty { parts.append(t) }
        return parts.isEmpty ? "-" : parts.joined(separator: " ")
    }

    /// 路径文案："队列（队列名）"/"响铃组"/原样（响铃组名称另起一行，不并入路径）
    private var pathText: String {
        guard let pt = record.pathType, !pt.isEmpty else { return "-" }
        let name: String
        switch pt {
        case "Queue":     name = "队列"
        case "RingGroup": name = "响铃组"
        default:          name = pt
        }
        if pt != "RingGroup", let pn = record.pathName, !pn.isEmpty {
            return "\(name)（\(pn)）"
        }
        return name
    }

    /// 响铃组名称/号码：各一行展示，空值显示 "-"（对齐 iOS CDRDetailViewController.m）
    private var ringGroupNameText: String? {
        guard record.pathType == "RingGroup" else { return nil }
        if let pn = record.pathName, !pn.isEmpty { return pn }
        return "-"
    }

    private var ringGroupNumberText: String? {
        guard record.pathType == "RingGroup" else { return nil }
        if let pn = record.pathNumber, !pn.isEmpty { return pn }
        return "-"
    }

    /// 被接听者：名称优先回落号码，两者都空不显示该行（对齐 :127-130）
    private var answeredByText: String? {
        if let n = record.answeredByName, !n.isEmpty { return n }
        if let n = record.answeredByNumber, !n.isEmpty { return n }
        return nil
    }

    /// 处理状态只读映射，未知值不显示该行（对齐 :131-135）
    private var processText: String? {
        switch record.processResult {
        case "unprocessed": return "未处理"
        case "processing":  return "处理中"
        case "processed":   return "已处理"
        default:            return nil
        }
    }

    /// 删除 ID 双轨展示（对齐 :138-147）
    private var deleteIdText: String {
        if record.isNewRecord(), let newId = record.cdrNewId, !newId.isEmpty {
            return "new: \(newId)"
        }
        return "old: \(record.cdrId)"
    }

    /// Call Back 显隐：Queue 且非本人接听 → 隐藏（对齐 :196-203）
    private var callButtonVisible: Bool {
        if record.pathType == "Queue" {
            guard let answered = record.answeredByNumber, !answered.isEmpty else { return false }
            return answered == YLSSDK.shared().loginManager.ylsUserNumber()
        }
        return true
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    GroupBox("呼叫信息") {
                        VStack(alignment: .leading, spacing: 8) {
                            infoRow("类型", statusText)
                            infoRow("通话时长", formatDuration(Int(record.talkDuration)))
                            infoRow("响铃时长", formatDuration(Int(record.ringDuration)))
                            infoRow("时间", timeText)
                        }
                        .padding(.vertical, 4)
                    }

                    // 队列信息区块：仅 pathType 非空显示（对齐 iOS CDRDetailViewController.m setupSections）
                    if let pt = record.pathType, !pt.isEmpty {
                        GroupBox("队列信息") {
                            VStack(alignment: .leading, spacing: 8) {
                                infoRow("路径", pathText)
                                if let ringGroup = ringGroupNameText {
                                    infoRow("响铃组", ringGroup)
                                }
                                if let ringGroupNumber = ringGroupNumberText {
                                    infoRow("响铃组号码", ringGroupNumber)
                                }
                                if let answered = answeredByText {
                                    infoRow("被接听者", answered)
                                }
                                if let process = processText {
                                    infoRow("处理状态", process)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    GroupBox("调试信息") {
                        VStack(alignment: .leading, spacing: 8) {
                            infoRow("callID", record.callID ?? "-")
                            infoRow("flag", record.flag ?? "-")
                            infoRow("删除ID", deleteIdText)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if callButtonVisible {
                Divider()
                HStack {
                    Spacer()
                    Button {
                        callBack()
                    } label: {
                        Label("Call Back", systemImage: "phone")
                            .padding(.horizontal, 8)
                    }
                    .controlSize(.large)
                    Spacer()
                }
                .padding(12)
            }
        }
        .frame(minWidth: 320, minHeight: 360)
    }

    /// 头部：主名（未接红）+ 号码 + "状态 · 日期 时间"（对齐 buildHeadView :229-268）
    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(displayName)
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundColor(record.status == .missed ? Self.missedRed : .primary)
            Text(record.number ?? "-")
                .foregroundColor(.secondary)
            Text("\(statusText) · \(timeText)")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }

    /// 外呼（对齐 MenuView.swift:65-71 现有写法 + CDRDetailViewController.m:322-325）
    private func callBack() {
        guard let number = record.number, !number.isEmpty else { return }
        let sipCall = YLSSipCall()
        sipCall.callNumber = number
        YLSCallTool.share().start(sipCall) { _ in
            YLSSDKData.shared.popCallView()
        }
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(key)
                .foregroundColor(.secondary)
                .frame(width: 80, alignment: .leading)
            // 调试 ID 可选中复制
            Text(value).textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}
