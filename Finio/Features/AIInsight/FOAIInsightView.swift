import SwiftUI

struct FOAIInsightView: View {
    @State private var insight: String = ""
    @State private var isGenerating = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // AI Hero Card
                    ZStack(alignment: .bottomLeading) {
                        LinearGradient(
                            colors: [Color.foAccentDark, Color.foAccent, Color(red: 0.5, green: 0.8, blue: 1.0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.title)
                                .foregroundStyle(.white)
                            Text("AI 财务助手")
                                .font(.title2.bold())
                                .foregroundStyle(.white)
                            Text("基于你的消费、持仓和市场行情\n给出个性化洞察与建议")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.9))
                                .lineSpacing(4)
                        }
                        .padding(20)
                    }
                    .frame(height: 160)
                    .shadow(color: Color.foAccent.opacity(0.35), radius: 12, y: 4)
                    .padding(.horizontal, 16)

                    // Generate Button
                    Button {
                        generateInsight()
                    } label: {
                        HStack(spacing: 10) {
                            if isGenerating {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(0.85)
                            } else {
                                Image(systemName: "wand.and.stars")
                            }
                            Text(isGenerating ? "分析中..." : "生成今日洞察")
                                .font(.subheadline.bold())
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background {
                            if isGenerating {
                                Color.foTextSecondary
                            } else {
                                FOGradient.accent
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(isGenerating)
                    .padding(.horizontal, 16)

                    // Insight Content
                    if !insight.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Image(systemName: "doc.text.magnifyingglass")
                                    .foregroundStyle(Color.foAccent)
                                Text("洞察报告")
                                    .font(.headline)
                                    .foregroundStyle(Color.foTextPrimary)
                                Spacer()
                                Text(Date().formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption)
                                    .foregroundStyle(Color.foTextSecondary)
                            }
                            Divider()
                            Text(insight)
                                .font(.body)
                                .foregroundStyle(Color.foTextPrimary)
                                .lineSpacing(6)
                        }
                        .padding(16)
                        .background(Color.foCard)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
                        .padding(.horizontal, 16)
                    }

                    // Coming Soon Capabilities
                    VStack(alignment: .leading, spacing: 10) {
                        Text("即将上线")
                            .font(.headline)
                            .foregroundStyle(Color.foTextPrimary)
                        ForEach(FOAICapability.allCases) { cap in
                            FOAICapabilityRow(capability: cap)
                        }
                    }
                    .padding(16)
                    .background(Color.foCard)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 32)
                }
                .padding(.vertical, 16)
            }
            .background(Color.foBackground)
            .navigationTitle("AI 洞察")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private func generateInsight() {
        isGenerating = true
        // TODO: AIContextBuilder → AIContextSerializer → MNNEngine
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            insight = "（MNN 模型尚未集成，占位文案）\n\n根据你本月的消费数据，餐饮支出占比较高，建议适当控制外食频率。当前市场黄金价格处于高位，可考虑适度减仓锁定收益。A股整体偏弱，建议保持现有仓位观望。"
            isGenerating = false
        }
    }
}

enum FOAICapability: String, CaseIterable, Identifiable {
    case smartCategory, spendingInsight, investmentAdvice
    var id: String { rawValue }
    var title: String {
        switch self {
        case .smartCategory: return "智能分类"
        case .spendingInsight: return "消费洞察"
        case .investmentAdvice: return "持仓建议"
        }
    }
    var subtitle: String {
        switch self {
        case .smartCategory: return "输入描述自动识别交易分类"
        case .spendingInsight: return "分析月度消费结构与趋势"
        case .investmentAdvice: return "结合行情给出个性化建议"
        }
    }
    var icon: String {
        switch self {
        case .smartCategory: return "tag.fill"
        case .spendingInsight: return "chart.pie.fill"
        case .investmentAdvice: return "chart.line.uptrend.xyaxis"
        }
    }
}

private struct FOAICapabilityRow: View {
    let capability: FOAICapability
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.foAccent.opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(systemName: capability.icon)
                    .font(.caption.bold())
                    .foregroundStyle(Color.foAccent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(capability.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.foTextPrimary)
                Text(capability.subtitle)
                    .font(.caption)
                    .foregroundStyle(Color.foTextSecondary)
            }
            Spacer()
            Text("开发中")
                .font(.caption2.bold())
                .foregroundStyle(Color.foPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.foPrimary.opacity(0.1))
                .clipShape(Capsule())
        }
    }
}

#Preview {
    FOAIInsightView()
}
