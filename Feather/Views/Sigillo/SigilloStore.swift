//
//  SigilloStore.swift
//  Sigillo
//
//  Collegamento all'app originale sull'App Store.
//

import SwiftUI
import NukeUI

struct SigilloStoreItem: Decodable, Identifiable {
	let trackId: Int
	let trackName: String
	let artistName: String?
	let artworkUrl100: URL?
	let trackViewUrl: URL
	
	var id: Int { trackId }
}

enum SigilloStore {
	private struct Response: Decodable {
		let results: [SigilloStoreItem]
	}
	
	private static func _fetch(_ path: String, _ query: [String: String]) async throws -> [SigilloStoreItem] {
		var components = URLComponents(string: "https://itunes.apple.com/\(path)")!
		components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
		let (data, _) = try await URLSession.shared.data(from: components.url!)
		return try JSONDecoder().decode(Response.self, from: data).results
	}
	
	/// solo l'app con lo stesso identificativo: mai indovinata dal nome
	static func original(_ identifier: String?) async -> URL? {
		guard let identifier, !identifier.isEmpty else { return nil }
		return try? await _fetch("lookup", ["bundleId": identifier, "country": "it"]).first?.trackViewUrl
	}
	
	static func search(_ name: String) async throws -> [SigilloStoreItem] {
		try await _fetch("search", ["term": name, "country": "it", "entity": "software", "limit": "10"])
	}
	
	/// toglie le aggiunte tipiche delle versioni modificate
	static func cleanName(_ name: String) -> String {
		let clean = name
			.replacingOccurrences(of: #"\(.*?\)|\[.*?\]|\+"#, with: "", options: .regularExpression)
			.trimmingCharacters(in: .whitespacesAndNewlines)
		return clean.isEmpty ? name : clean
	}
}

struct SigilloStoreQuery: Identifiable {
	let name: String
	var id: String { name }
}

// MARK: - Card
struct SigilloStoreCard: View {
	let identifier: String?
	let name: String
	
	@State private var _url: URL?
	@State private var _isChecking = true
	@State private var _search: SigilloStoreQuery?
	
	var body: some View {
		Button {
			if let url = _url {
				UIApplication.shared.open(url)
			} else {
				_search = SigilloStoreQuery(name: SigilloStore.cleanName(name))
			}
		} label: {
			HStack(spacing: 12) {
				Image(systemName: _url == nil && !_isChecking ? "magnifyingglass" : "bag")
					.font(.title2)
					.foregroundStyle(Color.accentColor)
					.frame(width: 30)
				VStack(alignment: .leading, spacing: 2) {
					Text(_url == nil && !_isChecking ? "Cerca sull'App Store" : "Vedi l'originale")
						.font(.headline)
						.foregroundStyle(Color.primary)
					Text(_subtitle)
						.font(.footnote)
						.foregroundStyle(.secondary)
				}
				Spacer()
				if _isChecking {
					ProgressView()
				} else {
					Image(systemName: _url == nil ? "chevron.right" : "arrow.up.forward")
						.foregroundStyle(.secondary)
				}
			}
			.padding(14)
			.background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
		}
		.buttonStyle(.plain)
		.disabled(_isChecking)
		.task(id: identifier) {
			_isChecking = true
			_url = await SigilloStore.original(identifier)
			_isChecking = false
		}
		.sheet(item: $_search) { query in
			SigilloStoreSearch(name: query.name)
		}
	}
	
	private var _subtitle: String {
		if _isChecking { return "Cerco sull'App Store…" }
		return _url == nil ? "Originale non trovato con certezza" : "Apri sull'App Store"
	}
}

// MARK: - Search
struct SigilloStoreSearch: View {
	@Environment(\.dismiss) private var _dismiss
	let name: String
	
	@State private var _items: [SigilloStoreItem]?
	@State private var _failed = false
	
	var body: some View {
		NavigationView {
			Group {
				if _failed {
					Text("Ricerca non riuscita. Controlla la connessione e riprova.")
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
						.padding()
				} else if let items = _items {
					if items.isEmpty {
						Text("Nessun risultato sull'App Store italiano")
							.foregroundStyle(.secondary)
					} else {
						List(items) { item in
							Button {
								UIApplication.shared.open(item.trackViewUrl)
							} label: {
								_row(item)
							}
						}
					}
				} else {
					ProgressView()
				}
			}
			.navigationTitle(name)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button("Chiudi") { _dismiss() }
				}
			}
		}
		.task {
			do {
				_items = try await SigilloStore.search(name)
			} catch {
				_failed = true
			}
		}
	}
	
	private func _row(_ item: SigilloStoreItem) -> some View {
		HStack(spacing: 12) {
			LazyImage(url: item.artworkUrl100) { state in
				if let image = state.image {
					image.resizable().scaledToFit()
				} else {
					Color(uiColor: .tertiarySystemFill)
				}
			}
			.frame(width: 52, height: 52)
			.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
			VStack(alignment: .leading, spacing: 2) {
				Text(item.trackName)
					.font(.headline)
					.foregroundStyle(Color.primary)
					.lineLimit(2)
				Text(item.artistName ?? "")
					.font(.footnote)
					.foregroundStyle(.secondary)
					.lineLimit(1)
			}
		}
	}
}
