#if canImport(SwiftUI)
import SwiftUI
import FieldnoteCore
import FieldnoteJobsUI

@main
struct FieldnoteDemoApp: App {
    @StateObject private var store = DemoJobStore()

    var body: some Scene {
        WindowGroup("ResumeTune") {
            DemoShellView(store: store)
                .frame(minWidth: 1020, minHeight: 720)
                .preferredColorScheme(.light)
        }
        .defaultSize(width: 1300, height: 850)
    }
}

@MainActor
fileprivate final class DemoJobStore: ObservableObject {
    @Published var jobs: [JobApplication] = []
    @Published var loadError: String?
    @Published var notice: String?
    private var repository: (any ApplicationRepository)?

    init() {
        do {
            let localRepository = try LocalJSONApplicationRepository()
            jobs = try localRepository.listApplications()
            repository = localRepository
        } catch {
            loadError = "Unable to load local job data: \(error.localizedDescription)"
        }
    }

    func save(_ job: JobApplication, editing: Bool, expected: Date? = nil) throws {
        guard let repository else {
            throw CocoaError(.fileReadUnknown)
        }
        try repository.saveApplication(job, expectedUpdatedAt: expected)
        jobs = try repository.listApplications()
        notice = editing ? "Changes saved for \(job.company)."
                         : "\(job.company) was added to your applications."
    }
}

private enum DemoRoute: Equatable {
    case applications
    case add
    case edit(JobApplication)
    case tailor(UUID)
}

private struct DemoShellView: View {
    @ObservedObject var store: DemoJobStore
    @State private var route: DemoRoute = .applications

    var body: some View {
        HStack(spacing: 0) {
            DemoSidebar(onApplications: { route = .applications })
                .frame(width: 235)
            Divider()

            Group {
                switch route {
                case .applications:
                    applicationsPage
                case .add:
                    JobFormView(
                        onCancel: { route = .applications },
                        onSave: { job in
                            try store.save(job, editing: false)
                            route = .applications
                        }
                    )
                case .edit(let job):
                    if store.jobs.contains(where: { $0.id == job.id }) {
                        JobFormView(
                            existingJob: job,
                            onCancel: { route = .applications },
                            onSave: { updated in
                                try store.save(updated, editing: true, expected: job.updatedAt)
                                route = .applications
                            }
                        )
                        .id(job.id)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "briefcase")
                                .font(.system(size: 30))
                            Text("Job not found")
                                .font(.title2.bold())
                            Button("Back to applications") {
                                route = .applications
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .tailor(let id):
                    if let job = store.jobs.first(where: { $0.id == id }) {
                        ResumeTailoringView(job: job, onBack: { route = .applications })
                    } else {
                        Button("Back to applications") { route = .applications }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(red: 0.99, green: 0.99, blue: 0.98))
    }

    private var applicationsPage: some View {
        VStack(spacing: 0) {
            if let error = store.loadError {
                Text(error).foregroundStyle(.red).padding()
            }
            if let notice = store.notice {
                Text(notice).foregroundStyle(.secondary).padding(.top, 8)
            }
            KanbanBoardView(jobs: store.jobs, onAdd: {
                route = .add
            }, onEdit: { job in
                route = .edit(job)
            }, onStatusChange: { job, status in
                var updated = job
                updated.status = status
                do {
                    try store.save(updated, editing: true, expected: job.updatedAt)
                } catch {
                    store.notice = "Could not move job: \(error.localizedDescription)"
                }
            }, onTailor: { job in
                route = .tailor(job.id)
            }, isEnabled: store.loadError == nil)
        }
    }

}

private struct DemoSidebar: View {
    let onApplications: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 12) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 21))
                    .foregroundStyle(.white)
                    .frame(width: 37, height: 37)
                    .background(Color(red: 0.15, green: 0.40, blue: 0.26))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: -3) {
                    Text("Resume")
                    Text("Tune")
                }
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .fixedSize(horizontal: true, vertical: false)
            }

            .padding(.horizontal, 13)

            VStack(alignment: .leading, spacing: 13) {
                Button(action: onApplications) {
                    Label("Applications", systemImage: "briefcase.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 13)
                        .background(Color(red: 0.78, green: 0.87, blue: 0.78))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color(red: 0.09, green: 0.32, blue: 0.18))

                Label("Home", systemImage: "house")
                Label("Saved jobs", systemImage: "bookmark")
                Label("Notes", systemImage: "note.text")
                Label("Settings", systemImage: "gearshape")
            }
            .font(.system(size: 15))
            .foregroundStyle(.black)
            .padding(.horizontal, 6)

            Spacer()
            Text("Local checkpoint preview")
                .font(.system(size: 12))
                .foregroundStyle(Color(white: 0.38))
                .padding(.horizontal, 13)
        }
        .padding(.horizontal, 15)
        .padding(.top, 27)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.95, green: 0.96, blue: 0.93))
    }
}
#else
// Tests can run on Linux; the user interface itself needs macOS + SwiftUI.
@main
struct FieldnoteDemoUnavailable {
    static func main() {
        print("ResumeTune's SwiftUI demo requires macOS 13 or newer.")
    }
}
#endif
