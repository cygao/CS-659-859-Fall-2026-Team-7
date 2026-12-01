#if canImport(SwiftUI)
import SwiftUI
import FieldnoteCore

/// A presentation-only board. The caller owns navigation, saves, and error handling.
struct KanbanBoardView: View {
    let jobs: [JobApplication]
    let onAdd: () -> Void
    let onEdit: (JobApplication) -> Void
    let onStatusChange: (JobApplication, ApplicationStatus) -> Void
    let onTailor: (JobApplication) -> Void
    var isEnabled = true

    @State private var search = ""

    private let green = Color(red: 0.14, green: 0.37, blue: 0.24)
    private let ink = Color(red: 0.08, green: 0.20, blue: 0.13)

    private var matchingJobs: [JobApplication] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return jobs.filter {
            query.isEmpty || $0.company.localizedCaseInsensitiveContains(query)
                || $0.title.localizedCaseInsensitiveContains(query)
        }
        .sorted {
            if $0.updatedAt == $1.updatedAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.updatedAt > $1.updatedAt
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Applications")
                        .font(.system(size: 35, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    Text("Track your progress and prepare a resume for each role.")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                Button(action: onAdd) {
                    Label("Add job", systemImage: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .foregroundStyle(.white)
                        .background(green)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
            }

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search company or role", text: $search)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Search applications by company or role")
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(12)
            .background(.white)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.gray.opacity(0.22)))
            .frame(maxWidth: 420)

            if jobs.isEmpty {
                emptyState(
                    title: "No saved jobs yet",
                    message: "Add a job to start tracking your applications.",
                    buttonTitle: "Add your first job",
                    action: onAdd
                )
            } else if matchingJobs.isEmpty {
                emptyState(
                    title: "No matching applications",
                    message: "Try another company or role, or clear your search.",
                    buttonTitle: "Clear search",
                    action: { search = "" }
                )
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Scroll horizontally to see all stages.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ScrollViewReader { proxy in
                        ScrollView([.horizontal, .vertical]) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(ApplicationStatus.allCases) { status in
                                    column(status).id(status)
                                }
                            }
                            .padding(.bottom, 12)
                        }
                        .onAppear {
                            // Wait for layout before aligning the first column.
                            DispatchQueue.main.async {
                                proxy.scrollTo(ApplicationStatus.interested, anchor: .leading)
                            }
                        }
                    }
                }
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(red: 0.99, green: 0.99, blue: 0.98))
    }

    private func column(_ status: ApplicationStatus) -> some View {
        let columnJobs = matchingJobs.filter { $0.status == status }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(status.rawValue)
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text("\(columnJobs.count)")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(green.opacity(0.10))
                    .clipShape(Capsule())
                    .accessibilityLabel("\(columnJobs.count) \(status.rawValue) applications")
            }
            .foregroundStyle(ink)

            ForEach(columnJobs) { job in
                card(job)
            }

            if columnJobs.isEmpty {
                Text("No jobs in this stage")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: 235, alignment: .topLeading)
        .frame(minHeight: 430, alignment: .topLeading)
        .background(Color(red: 0.94, green: 0.95, blue: 0.92))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func card(_ job: JobApplication) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { onEdit(job) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(job.company)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(ink)
                    Text(job.title)
                        .font(.system(size: 14))
                        .foregroundStyle(Color(white: 0.30))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(job.title) at \(job.company)")

            Text("Updated \(job.updatedAt.formatted(date: .abbreviated, time: .omitted))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Picker("Stage", selection: Binding(
                get: { job.status },
                set: { status in
                    if status != job.status { onStatusChange(job, status) }
                }
            )) {
                ForEach(ApplicationStatus.allCases) { status in
                    Text(status.rawValue).tag(status)
                }
            }
            .pickerStyle(.menu)
            .font(.system(size: 12))
            .accessibilityLabel("Application stage for \(job.company)")

            Button { onTailor(job) } label: {
                Label("Tailor resume", systemImage: "doc.text")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(green)
            .accessibilityLabel("Tailor resume for \(job.title) at \(job.company)")
        }
        .padding(14)
        .background(.white)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.18)))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .disabled(!isEnabled)
    }

    private func emptyState(title: String, message: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "tray")
                .font(.system(size: 34))
                .foregroundStyle(green)
            Text(title).font(.title2.bold()).foregroundStyle(ink)
            Text(message).foregroundStyle(.secondary)
            Button(buttonTitle, action: action)
                .buttonStyle(.borderedProminent)
                .tint(green)
                .disabled(!isEnabled)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
