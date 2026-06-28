import SwiftUI

struct TemplatesView: View {
    @State private var templates = AppTemplate.builtInTemplates

    private let columns = [
        GridItem(.adaptive(minimum: 160), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                ForEach(TemplateCategory.allCases, id: \.self) { category in
                    let items = templates.filter { $0.category == category }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(category.displayName, systemImage: category.iconName)
                                .font(.headline)
                                .padding(.horizontal)

                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(items.indices, id: \.self) { index in
                                    TemplateCardView(
                                        template: items[index],
                                        onDeploy: {
                                            templates[index].isDeployed = true
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                }
            }
            .navigationTitle("模板")
            .background(Color(.systemGroupedBackground))
        }
    }
}

struct TemplateCardView: View {
    let template: AppTemplate
    let onDeploy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: template.iconName)
                    .font(.title2)
                    .foregroundStyle(template.isDeployed ? .green : .accentColor)
                    .frame(width: 32, height: 32)
                Spacer()
                if template.isDeployed {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.subheadline)
                }
            }

            Text(template.name)
                .font(.headline)

            Text(template.description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack(spacing: 8) {
                Label("\(template.requiresMemoryMB) MB", systemImage: "memorychip")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Label("\(template.requiresDiskSizeGB) GB", systemImage: "internaldrive")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button(template.isDeployed ? "已部署" : "一键部署") {
                onDeploy()
            }
            .buttonStyle(.borderedProminent)
            .disabled(template.isDeployed)
            .frame(maxWidth: .infinity)
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }
}
