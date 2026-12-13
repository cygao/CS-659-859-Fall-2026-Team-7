#if canImport(SwiftUI)
import SwiftUI
import FieldnoteCore

/// Review uses a snapshot of the saved master. Unsaved editor text is never generated from.
@MainActor
struct ResumeTailoringView: View {
    let job: JobApplication
    let onBack: () -> Void
    private let repository: LocalJSONResumeRepository?
    private let isWorkspaceCurrent: @MainActor () -> Bool
    // A custom action owns any writes it performs before it returns. It must
    // enforce its own cancellation and workspace checks before those writes.
    private let generateAction: ((JobApplication) async throws -> [ResumeSuggestion])?
    private let providerLabel: String
    @State private var name = "Master resume"
    @State private var content = ""
    @State private var savedContent = ""
    @State private var savedName = "Master resume"
    @State private var loadedMasterResume: Resume?
    @State private var suggestions: [ResumeSuggestion] = []
    @State private var versions: [TailoredResume] = []
    @State private var error: String?
    @State private var notice: String?
    @State private var isGenerating = false
    @State private var generationTask: Task<Void, Never>?
    @State private var generationID: UUID?
    @State private var useAppleModel = true
    @State private var modelUnavailableReason: String?
    @State private var selectedSource = ""
    @State private var expandedVersions: Set<UUID> = []
    private let green = Color(red: 0.14, green: 0.37, blue: 0.24)

    init(job: JobApplication, repository: LocalJSONResumeRepository? = nil,
         isWorkspaceCurrent: @escaping @MainActor () -> Bool = { true },
         providerLabel: String = MockResumeTailoringService.providerDescription,
         generateAction: ((JobApplication) async throws -> [ResumeSuggestion])? = nil,
         onBack: @escaping () -> Void) {
        self.job = job
        self.repository = repository
        self.isWorkspaceCurrent = isWorkspaceCurrent
        self.providerLabel = providerLabel
        self.generateAction = generateAction
        self.onBack = onBack
    }

    private var hasUnsavedEdits: Bool { content != savedContent || name != savedName }
    private var pendingCount: Int { suggestions.filter { $0.decision == .pending }.count }
    private var sourceLines: [String] {
        let lines = savedContent.components(separatedBy: .newlines)
        return lines.filter { line in
            !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            lines.filter { $0 == line }.count == 1
        }
    }
    private var hasDuplicateLines: Bool {
        let lines = savedContent.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return Set(lines).count != lines.count
    }
    private var reviewAlreadySaved: Bool {
        let accepted = Set(suggestions.filter { $0.decision == .accepted }.map(\.id))
        return !accepted.isEmpty && versions.contains { Set($0.acceptedSuggestionIDs) == accepted }
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Button(action: onBack) { Label("Applications", systemImage: "chevron.left") }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Resume customizer").font(.system(size: 32, weight: .bold, design: .rounded))
                    Text("\(job.title) · \(job.company)").font(.title3)
                    Text(generateAction == nil ? (useAppleModel ? "Apple on-device model" : MockResumeTailoringService.providerDescription) : providerLabel)
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red).textSelection(.enabled)
                }
                if let notice {
                    Label(notice, systemImage: "checkmark.circle.fill").foregroundStyle(green)
                }
                HStack(alignment: .top, spacing: 24) {
                    masterEditor.frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Job description").font(.headline)
                        Text(job.description.isEmpty ? "Add a description in Edit job before requesting suggestions." : job.description)
                            .textSelection(.enabled)
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                Divider()
                if generateAction == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Suggestion source", selection: $useAppleModel) {
                            Text("Apple on-device model").tag(true)
                            Text("Mock formatting preview (no AI)").tag(false)
                        }.pickerStyle(.radioGroup).disabled(isGenerating)
                        if let modelUnavailableReason {
                            Text(modelUnavailableReason).font(.callout).foregroundStyle(.secondary)
                        }
                        if useAppleModel {
                            Text("Choose one line from your saved resume. The model can add unsupported claims. Check every detail before accepting.")
                                .font(.caption).foregroundStyle(.secondary)
                            if !sourceLines.isEmpty {
                                Picker("Resume line to tailor", selection: $selectedSource) {
                                    ForEach(sourceLines, id: \.self) { line in
                                        Text(line).tag(line)
                                    }
                                }
                                .disabled(isGenerating || hasUnsavedEdits)
                            } else {
                                Text("Save a resume with a unique, nonempty line to generate a suggestion.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if hasDuplicateLines {
                                Text("Repeated lines are unavailable. Make the line unique in the master resume to select it.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("The mock formats existing lines and does not use an AI model.")
                            .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Review suggestions").font(.title2.bold())
                        Text(suggestions.isEmpty ? "Generate suggestions from your saved master resume." : "\(pendingCount) undecided · Review every change before saving.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(isGenerating ? "Generating…" : (generateAction == nil && !useAppleModel ? "Generate mock suggestions" : "Generate suggestions")) { generate(proxy: proxy) }
                        .buttonStyle(.borderedProminent).tint(green)
                        .disabled(isGenerating || hasUnsavedEdits || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || job.description.isEmpty || (generateAction == nil && useAppleModel && (modelUnavailableReason != nil || !sourceLines.contains(selectedSource))))
                }
                if isGenerating { ProgressView("Preparing suggestions…") }
                Color.clear.frame(height: 0).id("review-results")
                ForEach(suggestions) { suggestion in suggestionCard(suggestion) }
                if !suggestions.isEmpty {
                    Button(reviewAlreadySaved ? "Version already saved" : "Save reviewed version") {
                        perform {
                            let saved = try store().saveTailoredResume(applicationID: job.id, expectedSuggestions: suggestions)
                            try reloadReview()
                            expandedVersions.insert(saved.id)
                            notice = "Tailored version saved. The master resume is unchanged."
                            DispatchQueue.main.async { withAnimation { proxy.scrollTo(saved.id, anchor: .center) } }
                        }
                    }.buttonStyle(.borderedProminent).tint(green)
                        .disabled(pendingCount > 0 || !suggestions.contains { $0.decision == .accepted } || reviewAlreadySaved)
                }
                Divider()
                Text("Saved versions").font(.title2.bold())
                if versions.isEmpty { Text("No tailored version saved for this job yet.").foregroundStyle(.secondary) }
                ForEach(versions.reversed()) { version in
                    DisclosureGroup("Saved \(version.savedAt.formatted(date: .abbreviated, time: .shortened))", isExpanded: Binding(
                        get: { expandedVersions.contains(version.id) },
                        set: { expanded in
                            if expanded { expandedVersions.insert(version.id) } else { expandedVersions.remove(version.id) }
                        }
                    )) {
                        Text(version.content).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                    }.padding(16).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 10)).id(version.id)
                }
            }.padding(32).frame(maxWidth: 1200, alignment: .leading)
        }.background(Color(red: 0.99, green: 0.99, blue: 0.98))
            .onAppear(perform: load)
            .onDisappear {
                generationTask?.cancel()
                generationTask = nil
                generationID = nil
                isGenerating = false
            }
        }
    }

    private var masterEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Master resume").font(.headline)
            Text("Paste plain text. Saving a tailored version never changes this source.").font(.callout).foregroundStyle(.secondary)
            TextField("Resume name", text: $name).textFieldStyle(.roundedBorder).accessibilityLabel("Resume name")
            TextEditor(text: $content).font(.body).frame(minHeight: 210)
                .padding(6).overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.3)))
                .accessibilityLabel("Master resume text")
            HStack {
                Button("Save master resume") {
                    perform {
                        let master = try store().saveMasterResume(name: name, content: content, expectedMasterResume: loadedMasterResume)
                        loadedMasterResume = master
                        savedName = master.name
                        savedContent = master.content
                        selectedSource = sourceLines.first ?? ""
                        notice = "Master resume saved. Generate suggestions when ready."
                    }
                }.buttonStyle(.bordered)
                if hasUnsavedEdits { Text("Unsaved edits").font(.caption).foregroundStyle(.secondary) }
            }
            if hasUnsavedEdits { Text("Save the master before generating suggestions.").font(.caption).foregroundStyle(.secondary) }
        }.padding(18).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 12))
            .disabled(isGenerating)
    }

    private func suggestionCard(_ suggestion: ResumeSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Original").font(.caption.bold()).foregroundStyle(.secondary)
                    Text(suggestion.sourceText).textSelection(.enabled)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Proposed").font(.caption.bold()).foregroundStyle(green)
                    Text(suggestion.proposedText).textSelection(.enabled)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(suggestion.rationale).font(.callout).foregroundStyle(.secondary)
            DisclosureGroup("Source resume used for this suggestion") {
                Text(suggestion.sourceResumeContent).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
            }.font(.callout)
            HStack {
                Text(suggestion.decision.rawValue).font(.callout.bold())
                Spacer()
                Button("Reject") { decide(suggestion, .rejected) }.buttonStyle(.bordered)
                Button("Accept") { decide(suggestion, .accepted) }.buttonStyle(.borderedProminent).tint(green)
            }
        }.padding(18).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func store() throws -> LocalJSONResumeRepository {
        if let repository { return repository }
        return try LocalJSONResumeRepository()
    }

    private func load() {
        modelUnavailableReason = AppleResumeSuggestionService().unavailableReason
        perform {
            if let resume = try store().loadMasterResume() {
                name = resume.name; content = resume.content
                savedName = resume.name; savedContent = resume.content
                loadedMasterResume = resume
                selectedSource = sourceLines.first ?? ""
            }
            try reloadReview()
        }
    }

    private func reloadReview() throws {
        suggestions = try store().listSuggestions(applicationID: job.id)
        versions = try store().loadTailoredResumes(applicationID: job.id)
    }

    private func decide(_ suggestion: ResumeSuggestion, _ decision: SuggestionDecision) {
        perform {
            try store().decideSuggestion(id: suggestion.id, decision: decision)
            try reloadReview()
        }
    }

    private func generate(proxy: ScrollViewProxy) {
        guard !isGenerating else { return }
        let id = UUID()
        generationID = id
        isGenerating = true
        generationTask = Task { @MainActor in
            defer {
                if generationID == id {
                    generationID = nil
                    generationTask = nil
                    isGenerating = false
                }
            }
            error = nil; notice = nil
            do {
                try requireCurrentWorkspace()
                if let generateAction {
                    let result = try await generateAction(job)
                    try requireCurrentWorkspace()
                    suggestions = result
                } else if useAppleModel {
                    let repository = try store()
                    guard let master = try repository.loadMasterResume() else { throw ResumeWorkflowError.missingResume }
                    guard master == loadedMasterResume else { throw ResumeWorkflowError.staleRevision }
                    let lines = master.content.components(separatedBy: .newlines)
                    let source = selectedSource
                    guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          lines.filter({ $0 == source }).count == 1 else { throw ResumeWorkflowError.invalidSource }
                    let result = try await AppleResumeSuggestionService().suggest(sourceText: source, jobContext: job.description)
                    try requireCurrentWorkspace()
                    guard try repository.loadMasterResume() == master else { throw ResumeWorkflowError.invalidSource }
                    try requireCurrentWorkspace()
                    suggestions = try repository.generateSuggestions(for: job, using: CapturedAppleSuggestion(
                        master: master, applicationID: job.id, sourceText: source, result: result))
                } else {
                    guard let master = loadedMasterResume else { throw ResumeWorkflowError.missingResume }
                    try requireCurrentWorkspace()
                    suggestions = try store().generateSuggestions(for: job, using: CapturedMockSuggestion(master: master))
                }
                try requireCurrentWorkspace()
                notice = "Suggestions ready. Review each change before saving."
                DispatchQueue.main.async { withAnimation { proxy.scrollTo("review-results", anchor: .top) } }
            } catch is CancellationError {
                // Navigation and workspace switches cancel generation silently.
            } catch {
                if !Task.isCancelled && isWorkspaceCurrent() {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func requireCurrentWorkspace() throws {
        try Task.checkCancellation()
        guard isWorkspaceCurrent() else { throw CancellationError() }
    }

    private func perform(_ action: () throws -> Void) {
        error = nil; notice = nil
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

/// The repository validates the captured source again while it holds its write lock.
private struct CapturedAppleSuggestion: ResumeTailoringService {
    let master: Resume
    let applicationID: UUID
    let sourceText: String
    let result: AppleResumeSuggestion

    func suggest(resume: Resume, job: JobApplication) throws -> [ResumeSuggestion] {
        guard resume == master, job.id == applicationID else { throw ResumeWorkflowError.invalidSource }
        return [ResumeSuggestion(applicationID: job.id, sourceResumeID: master.id,
            sourceResumeContent: master.content, sourceResumeUpdatedAt: master.updatedAt,
            sourceText: sourceText, proposedText: result.proposedText,
            rationale: "Apple on-device model: " + result.rationale)]
    }
}

private struct CapturedMockSuggestion: ResumeTailoringService {
    let master: Resume

    func suggest(resume: Resume, job: JobApplication) throws -> [ResumeSuggestion] {
        guard resume == master else { throw ResumeWorkflowError.staleRevision }
        return try MockResumeTailoringService().suggest(resume: resume, job: job)
    }
}
#endif
