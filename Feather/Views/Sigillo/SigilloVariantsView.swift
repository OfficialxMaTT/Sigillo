//
//  SigilloVariantsView.swift
//  Sigillo
//
//  Elenco compatto delle varianti proposte dalla repo di origine.
//

import SwiftUI
import AltSourceKit
import NimbleExtensions

struct SigilloVariantsView: View {
	let update: AppUpdate
	
	@State private var _searchText = ""
	
	private var _proposals: [AppUpdateProposal] {
		let others = Array(update.proposals.dropFirst(update.isSafe ? 1 : 0))
		let query = _searchText.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !query.isEmpty else { return others }
		return others.filter {
			$0.name.localizedCaseInsensitiveContains(query)
			|| ($0.subtitle ?? "").localizedCaseInsensitiveContains(query)
		}
	}
	
	var body: some View {
		List(_proposals) { proposal in
			NavigationLink {
				SourceAppsDetailView(sourceURL: update.sourceURL, source: update.repository, app: proposal.app)
			} label: {
				_row(proposal)
			}
		}
		.navigationTitle("Varianti")
		.navigationBarTitleDisplayMode(.inline)
		.searchable(text: $_searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca variante")
	}
	
	private func _row(_ proposal: AppUpdateProposal) -> some View {
		let size: Int64? = proposal.app.size ?? proposal.app.currentAppVersion?.size.map { Int64($0) }
		
		return VStack(alignment: .leading, spacing: 2) {
			Text(proposal.name)
				.font(.subheadline.bold())
				.lineLimit(2)
			if let subtitle = proposal.subtitle, !subtitle.isEmpty {
				Text(subtitle)
					.font(.footnote)
					.lineLimit(1)
			}
			Text([proposal.version, size?.formattedByteCount].compactMap { $0 }.joined(separator: " · "))
				.font(.footnote)
				.foregroundStyle(.secondary)
		}
	}
}
