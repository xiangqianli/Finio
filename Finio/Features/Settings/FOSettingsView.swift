import SwiftUI

struct FOSettingsView: View {
    @AppStorage("fo_icloud_sync") private var iCloudSync: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        ZStack {
                            FOGradient.primary
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .frame(width: 44, height: 44)
                            Image(systemName: "person.fill")
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Finio 用户")
                                .font(.headline)
                                .foregroundStyle(Color.foTextPrimary)
                            Text("管理你的财务数据")
                                .font(.caption)
                                .foregroundStyle(Color.foTextSecondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.foCard)
                }

                Section("数据同步") {
                    Toggle(isOn: $iCloudSync) {
                        Label("iCloud 多设备同步", systemImage: "icloud.fill")
                            .foregroundStyle(Color.foTextPrimary)
                    }
                    .tint(Color.foAccent)
                    .listRowBackground(Color.foCard)
                    if iCloudSync {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.foAccent)
                            Text("已开启 iCloud 同步，数据将在你的所有设备上同步")
                                .font(.caption)
                                .foregroundStyle(Color.foTextSecondary)
                        }
                        .listRowBackground(Color.foCard)
                    }
                }

                Section("AI 引擎") {
                    HStack {
                        Label("推理框架", systemImage: "cpu.fill")
                            .foregroundStyle(Color.foTextPrimary)
                        Spacer()
                        Text("MNN（即将集成）")
                            .font(.subheadline)
                            .foregroundStyle(Color.foTextSecondary)
                    }
                    .listRowBackground(Color.foCard)
                    HStack {
                        Label("运行方式", systemImage: "lock.shield.fill")
                            .foregroundStyle(Color.foTextPrimary)
                        Spacer()
                        Text("完全本地")
                            .font(.subheadline)
                            .foregroundStyle(Color.foAccent)
                    }
                    .listRowBackground(Color.foCard)
                }

                Section("行情") {
                    HStack {
                        Label("A股 / 基金", systemImage: "chart.bar.fill")
                            .foregroundStyle(Color.foTextPrimary)
                        Spacer()
                        Text("东方财富")
                            .font(.subheadline)
                            .foregroundStyle(Color.foTextSecondary)
                    }
                    .listRowBackground(Color.foCard)
                    HStack {
                        Label("美股 / 黄金", systemImage: "globe.americas.fill")
                            .foregroundStyle(Color.foTextPrimary)
                        Spacer()
                        Text("Yahoo Finance")
                            .font(.subheadline)
                            .foregroundStyle(Color.foTextSecondary)
                    }
                    .listRowBackground(Color.foCard)
                }

                Section("关于") {
                    HStack {
                        Text("版本")
                            .foregroundStyle(Color.foTextSecondary)
                        Spacer()
                        Text("1.0.0 (1)")
                            .foregroundStyle(Color.foTextSecondary)
                    }
                    .listRowBackground(Color.foCard)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.foBackground)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}

#Preview {
    FOSettingsView()
}
