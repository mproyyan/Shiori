import ShioriCore
import SwiftUI

/// Non-destructive Duplicate Finder screen for reviewing, ignoring, merging, or removing duplicate entries.
struct DuplicateFinderView: View {
    @State private var viewModel: DuplicateFinderViewModel
    let onOpenManga: (Int64) -> Void

    init(
        mangaRepository: any MangaRepository,
        chapterRepository: any ChapterRepository,
        trackerRepository: any TrackerRepository,
        onOpenManga: @escaping (Int64) -> Void
    ) {
        _viewModel = State(
            initialValue: DuplicateFinderViewModel(
                mangaRepository: mangaRepository,
                chapterRepository: chapterRepository,
                trackerRepository: trackerRepository
            )
        )
        self.onOpenManga = onOpenManga
    }

    var body: some View {
        List {
            if viewModel.isScanning {
                HStack {
                    ProgressView()
                    Text("Scanning library for duplicates…")
                        .font(.subheadline)
                }
            } else if viewModel.candidates.isEmpty {
                ContentUnavailableView(
                    "No Duplicates Found",
                    systemImage: "checkmark.seal",
                    description: Text("Your library looks clean.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(viewModel.candidates) { candidate in
                    Section("\(candidate.reason) · \(Int((candidate.confidence * 100).rounded()))%") {
                        mangaRow(candidate.mangaA, chapters: candidate.chapterCountA, read: candidate.readCountA)
                        mangaRow(candidate.mangaB, chapters: candidate.chapterCountB, read: candidate.readCountB)

                        HStack {
                            Button("Merge → First") {
                                Task { await viewModel.merge(candidate, keepPrimaryA: true) }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button("Merge → Second") {
                                Task { await viewModel.merge(candidate, keepPrimaryA: false) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Spacer()

                            Button("Keep Both") {
                                Task { await viewModel.ignore(candidate) }
                            }
                            .font(.caption)
                        }
                    }
                }
            }
        }
        .navigationTitle("Duplicate Finder")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Rescan") {
                    Task { await viewModel.scan() }
                }
                .disabled(viewModel.isScanning)
            }
        }
        .task { await viewModel.scan() }
        .alert(
            "Duplicate Finder",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil || viewModel.statusMessage != nil },
                set: {
                    if !$0 {
                        viewModel.errorMessage = nil
                        viewModel.statusMessage = nil
                    }
                }
            )
        ) {
            Button("OK") {
                viewModel.errorMessage = nil
                viewModel.statusMessage = nil
            }
        } message: {
            Text(viewModel.errorMessage ?? viewModel.statusMessage ?? "")
        }
    }

    private func mangaRow(_ manga: Manga, chapters: Int, read: Int) -> some View {
        Button {
            if let id = manga.id { onOpenManga(id) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(manga.title)
                    .font(.body.weight(.medium))
                Text("\(manga.sourceID) · \(read)/\(chapters) read")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }
}
