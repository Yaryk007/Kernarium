// SPDX-License-Identifier: GPL-2.0-or-later

import Observation
import SwiftUI
import UIKit

/// The one setup that runs at a time. It outlives the screens, as OneOS's
/// PrepareJob does: leaving Setting up does not stop it.
@Observable
final class OneOSSetupJob {
    static let shared = OneOSSetupJob()

    enum Step: Int, CaseIterable {
        case checkPhone, download, checkFiles, image, fixes, cleanup

        var title: String {
            switch self {
            case .checkPhone: "Checking your phone"
            case .download: "Downloading the system"
            case .checkFiles: "Checking the download"
            case .image: "Preparing the system"
            case .fixes: "Adding OneOS's fixes"
            case .cleanup: "Tidying up"
            }
        }
    }

    enum Outcome: Equatable { case finished, failed(String), cancelled }

    private(set) var system: OneOSSystem?
    private(set) var fromFile = false
    private(set) var step: Step = .checkPhone
    private(set) var progress: GuestSystemInstallProgress?
    private(set) var outcome: Outcome?
    private(set) var started = Date()
    private(set) var ended: Date?
    private(set) var stepStarted: [Step: Date] = [:]
    private(set) var stepEnded: [Step: Date] = [:]
    private var task: Task<Void, Never>?

    var busy: Bool { task != nil }

    /// The steps this setup takes: a picked file is not downloaded.
    var steps: [Step] { Step.allCases.filter { !(fromFile && $0 == .download) } }

    /// The whole setup's percent: finished steps, and the running step's share.
    var percent: Int {
        if outcome == .finished { return 100 }
        let all = steps
        guard let index = all.firstIndex(of: step) else { return 0 }
        let share = (fraction ?? 0) / Double(all.count)
        return min(99, Int((Double(index) / Double(all.count) + share) * 100))
    }

    /// The running step's own progress, when known.
    var fraction: Double? {
        switch progress {
        case .step(_, let fraction): min(max(fraction, 0), 1)
        case .downloading(_, let received, let total, _):
            total.flatMap { $0 > 0 ? min(Double(received) / Double($0), 1) : nil }
        default: nil
        }
    }

    func start(_ system: OneOSSystem, file: URL? = nil, keep folder: PickedFolder? = nil) {
        guard task == nil else { return }
        self.system = system
        fromFile = file != nil
        outcome = nil
        ended = nil
        progress = nil
        stepStarted = [:]
        stepEnded = [:]
        started = Date()
        enter(.checkPhone)
        let choice = system.choice
        let destination = SystemInstallation.directory(for: choice)
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            defer {
                UIApplication.shared.isIdleTimerDisabled = false
                withExtendedLifetime(folder) {}
                ended = Date()
                task = nil
            }
            do {
                let values = try? URL.libraryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                if let free = values?.volumeAvailableCapacityForImportantUsage, file == nil, free < system.requiredBytes {
                    throw OneOSSetupProblem.space(system.requiredBytes, free)
                }
                if choice == .custom, FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try await GuestSystemInstaller.install(choice, address: "", local: file, at: destination) { [weak self] update in
                    self?.receive(update)
                }
                enter(.cleanup)
                for step in steps { stepEnded[step] = stepEnded[step] ?? Date() }
                outcome = .finished
                OneOSPreferences.lastSystem = choice
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                outcome = Task.isCancelled || error is CancellationError ? .cancelled : .failed(error.localizedDescription)
                if outcome != .cancelled { UINotificationFeedbackGenerator().notificationOccurred(.error) }
            }
        }
    }

    func stop() { task?.cancel() }

    /// Forgets a finished setup once its screen has been left.
    func clear() {
        guard task == nil else { return }
        system = nil
        outcome = nil
        progress = nil
    }

    private func receive(_ update: GuestSystemInstallProgress) {
        progress = update
        switch update {
        case .downloading:
            enter(.download)
        case .working(let label):
            let text = label.lowercased()
            if text.contains("verif") || text.contains("checking") || text.contains("using the image") {
                enter(.checkFiles)
            } else if text.contains("patch") || text.contains("magisk") {
                enter(.fixes)
            } else {
                enter(.image)
            }
        case .step:
            enter(step.rawValue < Step.image.rawValue ? .image : step)
        }
    }

    private func enter(_ next: Step) {
        guard next.rawValue >= step.rawValue || stepStarted.isEmpty else { return }
        let now = Date()
        for earlier in steps where earlier.rawValue < next.rawValue {
            stepStarted[earlier] = stepStarted[earlier] ?? now
            stepEnded[earlier] = stepEnded[earlier] ?? now
        }
        step = next
        stepStarted[next] = stepStarted[next] ?? now
    }
}

nonisolated enum OneOSSetupProblem: LocalizedError {
    case space(Int64, Int64)

    var errorDescription: String? {
        switch self {
        case .space(let need, let free):
            "Space needed: \(OneOSFormat.bytes(need)) · \(OneOSFormat.bytes(free)) free. Free up space, then set it up again."
        }
    }
}

nonisolated enum OneOSFormat {
    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        if total < 60 { return "\(total) s" }
        if total < 3600 { return "\(total / 60) min \(total % 60) s" }
        return "\(total / 3600) h \(total % 3600 / 60) min"
    }
}

/// Setting up (setup_progress_screen.xml): the title, the whole setup's
/// percent, a card for the running step, then every step in one list.
struct OneOSSetupView: View {
    let system: OneOSSystem
    let done: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var job = OneOSSetupJob.shared
    @State private var confirmStop = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView {
                VStack(spacing: 0) {
                    Text(job.outcome == .finished ? "\(system.name) is set up" : "Setting up \(system.name)")
                        .font(.system(size: 30, weight: .bold))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(job.percent)% complete")
                        .font(.system(size: 16).monospacedDigit())
                        .foregroundStyle(OneOSTheme.secondary)
                        .padding(.top, 4)
                        .padding(.bottom, 20)

                    nowCard(now: context.date)

                    Text("Steps")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(OneOSTheme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 12)
                        .padding(.top, 20)
                        .padding(.bottom, 8)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(job.steps, id: \.self) { step in
                            stepRow(step, now: context.date)
                            if step != job.steps.last {
                                Divider().overlay(.white.opacity(0.1)).padding(.leading, 60)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .background(RoundedRectangle(cornerRadius: OneOSTheme.cardRadius, style: .continuous).fill(OneOSTheme.card))
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 110)
            }
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) { action.padding(.vertical, 12) }
        .background(OneOSTheme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(job.busy)
        .toolbar {
            if job.busy {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Back")
                }
            }
        }
        .alert("Stop setting up \(system.name)?", isPresented: $confirmStop) {
            Button("Stop setup", role: .destructive) { job.stop() }
            Button("Keep going", role: .cancel) {}
        }
        .onDisappear { if !job.busy { job.clear() } }
    }

    @ViewBuilder
    private func nowCard(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    switch job.outcome {
                    case .finished:
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).foregroundStyle(OneOSTheme.ok)
                    case .failed:
                        Image(systemName: "exclamationmark.circle.fill").font(.system(size: 26)).foregroundStyle(OneOSTheme.block)
                    case .cancelled:
                        Image(systemName: "xmark.circle.fill").font(.system(size: 26)).foregroundStyle(OneOSTheme.secondary)
                    case nil:
                        OneOSSpinner()
                    }
                }
                .frame(width: 28, height: 28)
                Text(nowTitle)
                    .font(.system(size: 18, weight: .bold))
            }
            Text(nowSub(now: now))
                .font(.system(size: 14))
                .foregroundStyle(OneOSTheme.secondary)
                .padding(.top, 10)
            ProgressView(value: job.outcome == .finished ? 1 : (job.fraction ?? 0))
                .progressViewStyle(OneOSBarStyle(indeterminate: job.fraction == nil && job.outcome == nil))
                .frame(height: 6)
                .padding(.top, 12)
            Text(numbers)
                .font(.system(size: 14).monospacedDigit())
                .foregroundStyle(OneOSTheme.secondary)
                .lineLimit(2, reservesSpace: true)
                .padding(.top, 10)
            if job.outcome == nil, !job.fromFile {
                Divider().overlay(.white.opacity(0.1)).padding(.vertical, 14)
                Text("Space needed").font(.system(size: 16, weight: .bold))
                Text("\(OneOSFormat.bytes(system.requiredBytes)) · \(OneOSFormat.bytes(OneOSChecks.freeBytes() ?? 0)) free")
                    .font(.system(size: 14).monospacedDigit())
                    .foregroundStyle(OneOSTheme.secondary)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: OneOSTheme.cardRadius, style: .continuous).fill(OneOSTheme.card))
        .accessibilityElement(children: .combine)
    }

    private var nowTitle: String {
        switch job.outcome {
        case .finished: "Done"
        case .failed: "Setup stopped"
        case .cancelled: "Setup stopped"
        case nil: job.step.title
        }
    }

    private func nowSub(now: Date) -> String {
        let elapsed = OneOSFormat.duration((job.ended ?? now).timeIntervalSince(job.started))
        switch job.outcome {
        case .finished: return "Done in \(elapsed)"
        case .failed(let message): return message
        case .cancelled: return "Nothing was set up. Tap Set up again any time."
        case nil:
            let index = (job.steps.firstIndex(of: job.step) ?? 0) + 1
            return "Setting up \(system.name) · Step \(index) of \(job.steps.count) · \(elapsed) so far"
        }
    }

    private var numbers: String {
        switch job.progress {
        case .downloading(_, let received, let total, let speed):
            var parts = [total.map { "\(OneOSFormat.bytes(received)) of \(OneOSFormat.bytes($0))" } ?? OneOSFormat.bytes(received)]
            if let speed, speed > 0 {
                parts.append("\(OneOSFormat.bytes(speed))/s")
                if let total, total > received {
                    parts.append("about \(OneOSFormat.duration(Double(total - received) / Double(speed))) left")
                }
            }
            return parts.joined(separator: " · ")
        case .step(let text, let fraction): return "\(text) · \(Int(fraction * 100))%"
        case .working(let text): return text
        case nil: return ""
        }
    }

    private func stepRow(_ step: OneOSSetupJob.Step, now: Date) -> some View {
        let finished = job.stepEnded[step] != nil && (job.outcome == .finished || step.rawValue < job.step.rawValue)
        let running = job.outcome == nil && step == job.step
        let failed = job.outcome != nil && job.outcome != .finished && step == job.step
        return HStack(spacing: 14) {
            Group {
                if finished {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(OneOSTheme.primaryText)
                } else if running {
                    OneOSSpinner()
                } else if failed {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(OneOSTheme.block)
                } else {
                    Image(systemName: "circle").foregroundStyle(OneOSTheme.stepPending)
                }
            }
            .font(.system(size: 24))
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title).font(.system(size: 16))
                    .foregroundStyle(finished || running ? .white : OneOSTheme.body)
                if let detail = stepDetail(step, finished: finished, running: running, now: now) {
                    Text(detail).font(.system(size: 14)).foregroundStyle(OneOSTheme.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }

    private func stepDetail(_ step: OneOSSetupJob.Step, finished: Bool, running: Bool, now: Date) -> String? {
        if finished, let start = job.stepStarted[step], let end = job.stepEnded[step] {
            return "Took \(OneOSFormat.duration(end.timeIntervalSince(start)))"
        }
        if running { return "In progress" }
        return nil
    }

    @ViewBuilder
    private var action: some View {
        switch job.outcome {
        case .finished:
            OneOSContainedButton(title: "Done", fill: OneOSTheme.prebootPrimary, action: done)
        case .failed, .cancelled:
            OneOSContainedButton(title: "Set up again", fill: OneOSTheme.prebootPrimary) { job.start(system) }
        case nil:
            OneOSContainedButton(title: "Stop setup", fill: OneOSTheme.buttonSecondary) { confirmStop = true }
        }
    }
}

/// One UI's progress bar: a 6pt rounded track with the primary blue fill.
struct OneOSBarStyle: ProgressViewStyle {
    var indeterminate = false

    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(OneOSTheme.ringTrack)
                if indeterminate {
                    TimelineView(.animation) { context in
                        let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                        Capsule().fill(OneOSTheme.primaryText)
                            .frame(width: proxy.size.width * 0.3)
                            .offset(x: (proxy.size.width * 1.3) * t - proxy.size.width * 0.3)
                    }
                    .clipShape(Capsule())
                } else {
                    Capsule().fill(OneOSTheme.primaryText)
                        .frame(width: proxy.size.width * (configuration.fractionCompleted ?? 0))
                        .animation(.easeOut(duration: 0.4), value: configuration.fractionCompleted)
                }
            }
        }
    }
}

/// OneOS's LoadingSpinner: a rotating arc.
struct OneOSSpinner: View {
    var color: Color = OneOSTheme.primaryText
    var lineWidth: CGFloat = 3

    var body: some View {
        TimelineView(.animation) { context in
            let angle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(angle))
                .padding(lineWidth / 2 + 1)
        }
        .accessibilityHidden(true)
    }
}
