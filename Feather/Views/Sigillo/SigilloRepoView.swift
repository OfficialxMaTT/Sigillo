//
//  SigilloRepoView.swift
//  Sigillo
//

import SwiftUI
import NimbleExtensions
import CoreData
import AltSourceKit
import NimbleViews

struct SigilloRepoView: View {
	@StateObject private var viewModel = SourcesViewModel.shared
	@State private var _url = ""
	@State private var _toDelete: AltSource?
	@State private var _isDeleting = false
	@State private var _isShowingOptions = false
	
	@FetchRequest(
		entity: AltSource.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)],
		animation: .snappy
	) private var _sources: FetchedResults<AltSource>
	
	var body: some View {
		NBNavigationView("Repository") {
			SigilloScreen(title: "Repository") {
				VStack(alignment: .leading, spacing: 10) {
					Text("Aggiungi una repository")
						.font(.headline)
					TextField("Incolla l'indirizzo", text: $_url)
						.keyboardType(.URL)
						.textInputAutocapitalization(.never)
						.autocorrectionDisabled()
						.padding(12)
						.background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
					Button {
						let text = _url.trimmingCharacters(in: .whitespacesAndNewlines)
						guard !text.isEmpty else { return }
						FR.handleSource(text) {
							DispatchQueue.main.async { _url = "" }
						}
					} label: {
						SigilloPill(title: "Aggiungi", prominent: true)
					}
					.buttonStyle(.borderless)
				}
				.sigilloCard()
				
				if !_sources.isEmpty {
					VStack(spacing: 10) {
						ForEach(_sources) { source in
							_row(source)
						}
					}
					.sigilloCard()
				}
				
				Button("Altre opzioni (importa, esporta, news)") {
					_isShowingOptions = true
				}
				.font(.subheadline)
				.frame(maxWidth: .infinity)
			}
			.sheet(isPresented: $_isShowingOptions) {
				SourcesView()
			}
			.refreshable {
				await viewModel.fetchSources(_sources, refresh: true)
			}
			.confirmationDialog("Eliminare la repository?", isPresented: $_isDeleting, titleVisibility: .visible) {
				Button("Elimina", role: .destructive) {
					if let source = _toDelete {
						Storage.shared.deleteSource(for: source)
					}
				}
				Button("Annulla", role: .cancel) {}
			}
		}
		.task(id: Array(_sources)) {
			await viewModel.fetchSources(_sources)
		}
	}
	
	private func _row(_ source: AltSource) -> some View {
		let repository = viewModel.sources[source]
		return HStack(spacing: 8) {
			NavigationLink {
				SigilloRepoDetailView(source: source)
			} label: {
				FRIconCellView(
					title: source.name ?? "Repository",
					subtitle: repository.map { "\($0.apps.count) app" } ?? (source.sourceURL?.absoluteString ?? ""),
					iconUrl: source.iconURL
				)
			}
			.buttonStyle(.plain)
			
			Menu {
				Button("Copia indirizzo", systemImage: "doc.on.doc") {
					UIPasteboard.general.string = source.sourceURL?.absoluteString
				}
				Button("Elimina", systemImage: "trash", role: .destructive) {
					_toDelete = source
					_isDeleting = true
				}
			} label: {
				Image(systemName: "ellipsis.circle")
					.font(.title3)
					.frame(width: 44, height: 44)
			}
		}
	}
}

struct SigilloRepoDetailView: View {
	@ObservedObject private var viewModel = SourcesViewModel.shared
	let source: AltSource
	
	var body: some View {
		SigilloScreen(title: source.name ?? "Repository") {
			if let repository = viewModel.sources[source] {
				SigilloAppList(title: "App", apps: repository.apps, sourceURL: source.sourceURL, repository: repository)
			} else {
				Text("Impossibile caricare questa repository.")
					.foregroundStyle(.secondary)
			}
		}
	}
}
