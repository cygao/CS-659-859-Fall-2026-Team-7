#if canImport(SwiftUI)
import SwiftUI
import FieldnoteCore
import UniformTypeIdentifiers

/// A presentation-only board. The caller owns navigation, saves, and error handling.
struct KanbanBoardView: View {
    let jobs: [JobApplication]
    let onAdd: () -> Void
    let onEdit: (JobApplication) -> Void
    let onStatusChange: (JobApplication, ApplicationStatus) -> Void
    let onTailor: (JobApplication) -> Void
    var isEnabled = true

    @State private var search = ""
    @State private var draggedJob: DraggedJob?
    @State private var targetedStatus: ApplicationStatus?

    private struct DraggedJob {
        let job: JobApplication
        let token: String
    }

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
                    Text("Drag the handle to move a card. Use Move to for keyboard access. Scroll to see all stages.")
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
        let accent = stageColor(status)
        let isTargeted = targetedStatus == status && draggedJob != nil && isEnabled
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: stageIcon(status))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Text(status.rawValue)
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text("\(columnJobs.count)")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(accent.opacity(0.12))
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
        .background(accent.opacity(isTargeted ? 0.15 : 0.07))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accent.opacity(isTargeted ? 0.8 : 0.16), lineWidth: isTargeted ? 2 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .onDrop(of: [UTType.utf8PlainText], isTargeted: Binding(
            get: { targetedStatus == status },
            set: { targeted in
                if targeted && draggedJob != nil && isEnabled { targetedStatus = status }
                else if targetedStatus == status { targetedStatus = nil }
            }
        )) { providers in
            guard isEnabled, let drag = draggedJob,
                  let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else {
                return false
            }
            provider.loadObject(ofClass: NSString.self) { value, _ in
                DispatchQueue.main.async {
                    guard let active = draggedJob, active.token == drag.token,
                          let token = value as? String, token == drag.token else { return }
                    draggedJob = nil
                    targetedStatus = nil
                    if drag.job.status != status { onStatusChange(drag.job, status) }
                }
            }
            return true
        }
    }

    private func card(_ job: JobApplication) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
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

                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color.gray.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .onDrag { dragProvider(for: job) }
                    .accessibilityLabel("Drag \(job.title) at \(job.company) to another stage")
                    .accessibilityHint("You can also use the Move to menu.")
                    .help("Drag to another stage")
            }

            Text("Updated \(job.updatedAt.formatted(date: .abbreviated, time: .omitted))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Menu {
                ForEach(ApplicationStatus.allCases.filter { $0 != job.status }) { status in
                    Button(status.rawValue) { onStatusChange(job, status) }
                }
            } label: {
                Label("Move to", systemImage: "arrow.right")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .accessibilityLabel("Move \(job.title) at \(job.company) to another stage")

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
        .onDrag { dragProvider(for: job) }
        .help("Drag this card to another stage, or use Move to.")
        .disabled(!isEnabled)
    }

    private func dragProvider(for job: JobApplication) -> NSItemProvider {
        guard isEnabled else { return NSItemProvider() }
        // Only a drag begun by this board is accepted, never an external job ID.
        let drag = DraggedJob(job: job, token: UUID().uuidString)
        draggedJob = drag
        return NSItemProvider(object: drag.token as NSString)
    }

    private func stageIcon(_ status: ApplicationStatus) -> String {
        switch status {
        case .interested: return "bookmark"
        case .applied: return "paperplane"
        case .interviewing: return "person.2"
        case .offer: return "star"
        case .closed: return "archivebox"
        }
    }

    private func stageColor(_ status: ApplicationStatus) -> Color {
        switch status {
        case .interested: return Color(red: 0.34, green: 0.39, blue: 0.52)
        case .applied: return Color(red: 0.17, green: 0.39, blue: 0.56)
        case .interviewing: return Color(red: 0.44, green: 0.34, blue: 0.58)
        case .offer: return Color(red: 0.18, green: 0.45, blue: 0.31)
        case .closed: return Color(red: 0.43, green: 0.43, blue: 0.42)
        }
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
