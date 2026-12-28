//
//  HomeView.swift
//  Sigillo
//

import CoreData
import AltSourceKit
import SwiftUI
import NimbleExtensions
import NimbleViews
import NukeUI

// MARK: - View
struct HomeView: View {
	@StateObject private var viewModel = SourcesViewModel.shared
	@AppStorage("Sigillo.homeSource") private var _selected = ""
	@State private var _category: String?
	@State private var _searchText = ""
	@State private var _isAddingPresenting = false
	
	@FetchRequest(
		entity: AltSource.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)],
		animation: .snappy
	) private var _sources: FetchedResults<AltSource>
	
	private var _current: AltSource? {
		_sources.first { $0.sourceURL?.absoluteString == _selected } ?? _sources.first
	}
	
	private var _query: String {
		_searchText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	// MARK: Body
	var body: some View {
		NBNavigationView("Home") {
			SigilloScreen(title: "Home") {
				if _sources.isEmpty {
					_empty()
				} else if _query.isEmpty {
					_repositoryMenu()
					_browse()
				} else {
					_results()
				}
			}
			.searchable(text: $_searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca in tutte le repo")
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
	private func _repositoryMenu() -> some View {
		Menu {
			Picker("Repository", selection: Binding(
				get: { _current?.sourceURL?.absoluteString ?? "" },
				set: {
					_selected = $0
					_category = nil
				}
			)) {
				ForEach(_sources) { source in
					Text(source.name ?? .localized("Unknown"))
						.tag(source.sourceURL?.absoluteString ?? "")
				}
			}
		} label: {
			HStack(spacing: 8) {
				Text(_current?.name ?? .localized("Unknown"))
					.font(.headline)
					.lineLimit(1)
				Image(systemName: "chevron.down")
					.font(.footnote.bold())
					.foregroundStyle(Color.accentColor)
			}
			.foregroundStyle(Color.primary)
			.padding(.horizontal, 16)
			.frame(height: 44)
			.background(Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)))
		}
	}
	
	// MARK: Categories
	private static let _other = "Altro"
	
	/// nome italiano della categoria indicata dalla repo
	private func _categoryName(_ app: ASRepository.App) -> String {
		let raw = (app.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		switch raw.lowercased() {
		case "", "other": return Self._other
		case "games", "game": return "Giochi"
		case "utilities", "utility": return "Utilità"
		case "social": return "Social"
		case "entertainment": return "Intrattenimento"
		case "developer": return "Sviluppo"
		case "lifestyle": return "Stile di vita"
		case "photo-video", "photo & video": return "Foto e video"
		case "productivity": return "Produttività"
		case "music": return "Musica"
		case "education": return "Istruzione"
		default: return raw.capitalized
		}
	}
	
	/// vuoto se nessuna app della repo ha una categoria
	private func _categories(_ repository: ASRepository) -> [String] {
		let names = Set(repository.apps.map { _categoryName($0) })
		if names.isEmpty || names == [Self._other] { return [] }
		let sorted = names.subtracting([Self._other]).sorted()
		return names.contains(Self._other) ? sorted + [Self._other] : sorted
	}
	
	private func _chips(_ categories: [String], selected: String?) -> some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(spacing: 8) {
				_chip("Tutte", isOn: selected == nil) { _category = nil }
				ForEach(categories, id: \.self) { name in
					_chip(name, isOn: selected == name) { _category = name }
				}
			}
		}
	}
	
	private func _chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title)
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
	
	// MARK: Store
	@ViewBuilder
	private func _browse() -> some View {
		if let source = _current, let repository = viewModel.sources[source] {
			let categories = _categories(repository)
			let category = _category.flatMap { categories.contains($0) ? $0 : nil }
			let apps = repository.apps.filter { category == nil || _categoryName($0) == category }
			
			if !categories.isEmpty {
				_chips(categories, selected: category)
			}
			_highlights(apps, source: source, repository: repository)
			_card(title: category ?? "App di \(source.name ?? repository.name ?? "")", apps: apps, source: source, repository: repository)
		} else if viewModel.isFinished {
			Text("Impossibile caricare questa repository. Trascina in basso per riprovare.")
				.foregroundStyle(.secondary)
		} else {
			ProgressView()
				.frame(maxWidth: .infinity)
		}
	}
	
	// MARK: Highlights
	
	/// le app scelte dalla repo, altrimenti le ultime aggiornate
	@ViewBuilder
	private func _highlights(_ apps: [ASRepository.App], source: AltSource, repository: ASRepository) -> some View {
		let ids: [String] = (repository.featuredApps ?? []).compactMap { $0 }
		let chosen = ids.compactMap { id in apps.first { $0.id == id } }
		let recent = apps
			.filter { $0.currentDate?.date != nil }
			.sorted { ($0.currentDate?.date ?? .distantPast) > ($1.currentDate?.date ?? .distantPast) }
		let list = chosen.isEmpty ? Array(recent.prefix(3)) : chosen
		
		if !list.isEmpty {
			VStack(alignment: .leading, spacing: 10) {
				Text(chosen.isEmpty ? "Aggiornate di recente" : "In evidenza")
					.font(.title3.bold())
				ScrollView(.horizontal, showsIndicators: false) {
					HStack(spacing: 12) {
						ForEach(list, id: \.uuid) { app in
							_highlight(app, source: source, repository: repository)
								.frame(width: min(UIScreen.main.bounds.width - (list.count > 1 ? 64 : 40), 420))
						}
					}
				}
			}
		}
	}
	
	private func _highlight(_ app: ASRepository.App, source: AltSource, repository: ASRepository) -> some View {
		let screenshots: [URL] = {
			if let urls = app.screenshotURLs, !urls.isEmpty { return urls }
			return app.screenshots?.iPhone ?? []
		}()
		
		return VStack(spacing: 0) {
			NavigationLink {
				SourceAppsDetailView(sourceURL: source.sourceURL, source: repository, app: app)
			} label: {
				_preview(app, screenshots: Array(screenshots.prefix(3)))
			}
			.buttonStyle(.plain)
			
			HStack(spacing: 8) {
				NavigationLink {
					SourceAppsDetailView(sourceURL: source.sourceURL, source: repository, app: app)
				} label: {
					FRIconCellView(
						title: app.currentName,
						subtitle: app.currentVersion.map { "Versione \($0)" } ?? "",
						iconUrl: app.iconURL
					)
				}
				.buttonStyle(.plain)
				SigilloGetButton(app: app, repository: repository, sourceURL: source.sourceURL)
			}
			.padding(14)
		}
		.background(Color(uiColor: .secondarySystemGroupedBackground))
		.clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
	}
	
	/// fino a tre foto affiancate; senza foto, l'icona grande
	private func _preview(_ app: ASRepository.App, screenshots: [URL]) -> some View {
		ZStack {
			LinearGradient(colors: [Color.accentColor, Color.indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
			
			if screenshots.isEmpty {
				_remoteImage(app.iconURL, radius: 22)
					.frame(width: 100, height: 100)
			} else {
				HStack(spacing: 10) {
					ForEach(screenshots, id: \.self) { url in
						_remoteImage(url, radius: 12)
					}
				}
				.padding(12)
			}
		}
		.frame(height: 200)
		.clipped()
		.contentShape(Rectangle())
		.accessibilityLabel("Apri \(app.currentName)")
	}
	
	private func _remoteImage(_ url: URL?, radius: CGFloat) -> some View {
		LazyImage(url: url) { state in
			if let image = state.image {
				image
					.resizable()
					.scaledToFit()
					.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
			} else {
				Color.clear
			}
		}
	}
	
	private func _card(title: String, apps: [ASRepository.App], source: AltSource, repository: ASRepository) -> some View {
		SigilloAppList(title: title, apps: apps, sourceURL: source.sourceURL, repository: repository)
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
