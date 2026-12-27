//
//  HomeView.swift
//  Sigillo
//

import CoreData
import AltSourceKit
import SwiftUI
import NimbleViews

// MARK: - View
struct HomeView: View {
	@StateObject private var viewModel = SourcesViewModel.shared
	@State private var _selected: URL?
	@State private var _searchText = ""
	@State private var _isAddingPresenting = false
	
	@FetchRequest(
		entity: AltSource.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)],
		animation: .snappy
	) private var _sources: FetchedResults<AltSource>
	
	private var _current: AltSource? {
		_sources.first { $0.sourceURL == _selected } ?? _sources.first
	}
	
	private var _query: String {
		_searchText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	// MARK: Body
	var body: some View {
		NBNavigationView("Home") {
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 16) {
					if _sources.isEmpty {
						_empty()
					} else if _query.isEmpty {
						_chips()
						_browse()
					} else {
						_results()
					}
				}
				.padding(.horizontal)
				.padding(.bottom, 24)
			}
			.background(Color(uiColor: .systemGroupedBackground))
			.searchable(text: $_searchText, prompt: "Cerca in tutte le repo")
			.refreshable {
				await viewModel.fetchSources(_sources, refresh: true)
			}
			.sheet(isPresented: $_isAddingPresenting) {
				SourcesAddView()
			}
		}
		.task(id: Array(_sources)) {
			await viewModel.fetchSources(_sources)
		}
	}
	
	// MARK: Repository selector
	private func _chips() -> some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(spacing: 8) {
				ForEach(_sources) { source in
					let isOn = source.sourceURL == _current?.sourceURL
					Button {
						_selected = source.sourceURL
					} label: {
						Text(source.name ?? .localized("Unknown"))
							.font(.subheadline.bold())
							.foregroundStyle(isOn ? Color.white : Color.primary)
							.padding(.horizontal, 16)
							.frame(height: 40)
							.background(
								Capsule().fill(isOn ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground))
							)
					}
					.buttonStyle(.plain)
				}
			}
		}
	}
	
	// MARK: Store
	@ViewBuilder
	private func _browse() -> some View {
		if let source = _current, let repository = viewModel.sources[source] {
			if let app = repository.apps.first {
				_featured(app, source: source, repository: repository)
			}
			_card(title: "App di \(source.name ?? repository.name ?? "")", apps: repository.apps, source: source, repository: repository)
		} else if viewModel.isFinished {
			Text("Impossibile caricare questa repository. Trascina in basso per riprovare.")
				.foregroundStyle(.secondary)
		} else {
			ProgressView()
				.frame(maxWidth: .infinity)
		}
	}
	
	private func _featured(_ app: ASRepository.App, source: AltSource, repository: ASRepository) -> some View {
		NavigationLink {
			SourceAppsDetailView(sourceURL: source.sourceURL, source: repository, app: app)
		} label: {
			VStack(alignment: .leading, spacing: 4) {
				Text("IN EVIDENZA · \(source.name ?? "")")
					.font(.caption.bold())
				Spacer(minLength: 24)
				Text(app.currentName)
					.font(.title.bold())
				if let version = app.currentVersion {
					Text("Versione \(version)")
						.font(.subheadline)
				}
			}
			.foregroundStyle(.white)
			.padding(18)
			.frame(maxWidth: .infinity, minHeight: 140, alignment: .leading)
			.background(
				LinearGradient(colors: [Color.accentColor, Color.indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
				in: RoundedRectangle(cornerRadius: 24, style: .continuous)
			)
		}
		.buttonStyle(.plain)
	}
	
	private func _card(title: String, apps: [ASRepository.App], source: AltSource, repository: ASRepository) -> some View {
		LazyVStack(alignment: .leading, spacing: 10) {
			Text(title)
				.font(.title3.bold())
			ForEach(apps, id: \.uuid) { app in
				HStack(spacing: 2) {
					NavigationLink {
						SourceAppsDetailView(sourceURL: source.sourceURL, source: repository, app: app)
					} label: {
						FRIconCellView(
							title: app.currentName,
							subtitle: SourceAppsCellView.appDescription(app: app),
							iconUrl: app.iconURL
						)
					}
					.buttonStyle(.plain)
					DownloadButtonView(sourceURL: source.sourceURL, source: repository, app: app)
				}
			}
		}
		.padding(16)
		.background(
			Color(uiColor: .secondarySystemGroupedBackground),
			in: RoundedRectangle(cornerRadius: 22, style: .continuous)
		)
	}
	
	// MARK: Search, grouped by repository
	@ViewBuilder
	private func _results() -> some View {
		let groups = _sources.compactMap { source -> (AltSource, ASRepository, [ASRepository.App])? in
			guard let repository = viewModel.sources[source] else { return nil }
			let apps = repository.apps.filter { $0.currentName.localizedCaseInsensitiveContains(_query) }
			return apps.isEmpty ? nil : (source, repository, apps)
		}
		
		if groups.isEmpty {
			Text("Nessuna app trovata")
				.foregroundStyle(.secondary)
				.frame(maxWidth: .infinity)
		} else {
			ForEach(groups, id: \.0.objectID) { source, repository, apps in
				_card(title: source.name ?? repository.name ?? "", apps: apps, source: source, repository: repository)
			}
		}
	}
	
	// MARK: Empty
	private func _empty() -> some View {
		VStack(spacing: 12) {
			Image(systemName: "wand.and.stars")
				.font(.largeTitle)
				.foregroundStyle(.tint)
			Text("Aggiungi la tua prima repository")
				.font(.headline)
			Button("Aggiungi") {
				_isAddingPresenting = true
			}
			.buttonStyle(.borderedProminent)
		}
		.frame(maxWidth: .infinity)
		.padding(.top, 80)
	}
}
