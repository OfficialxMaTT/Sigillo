//
//  SourceAppsDetailView.swift
//  Feather
//
//  Created by samsam on 7/25/25.
//

import SwiftUI
import Combine
import AltSourceKit
import NimbleViews
import NukeUI

// MARK: - SourceAppsDetailView
struct SourceAppsDetailView: View {
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	@State private var _isScreenshotPreviewPresented: Bool = false
	@State private var _selectedScreenshotIndex: Int = 0
	@State private var _keepExtensions = true
	@State private var _customize = false
	@State private var _separateCopy = false
	@State private var _certificate: Int?
	
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)]
	) private var _certificates: FetchedResults<CertificatePair>
	
	let sourceURL: URL?
	let source: ASRepository
	let app: ASRepository.App
	
	private var _choices: SigilloSignChoices {
		SigilloSignChoices(
			certificateIndex: _certificate ?? _storedSelectedCert,
			keepExtensions: _keepExtensions,
			separateCopy: _separateCopy,
			customize: _customize
		)
	}
	
	private var _screenshotList: [URL] {
		if let urls = app.screenshotURLs, !urls.isEmpty { return urls }
		return app.screenshots?.iPhone ?? []
	}
	
	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 20) {
				_top()
				_stats()
				SigilloStoreCard(identifier: app.id, name: app.currentName)
				
				if !_screenshotList.isEmpty {
					_screenshots(screenshotURLs: _screenshotList)
				}
				
				if let text = app.localizedDescription ?? app.subtitle {
					VStack(alignment: .leading, spacing: 6) {
						Text("Descrizione").font(.title3.bold())
						ExpandableText(text: text, lineLimit: 4)
					}
				}
				
				if let notes = app.currentAppVersion?.localizedDescription ?? app.versionDescription {
					VStack(alignment: .leading, spacing: 6) {
						Text("Novità").font(.title3.bold())
						Text(notes)
							.font(.subheadline)
							.foregroundStyle(.secondary)
						if let versions = app.versions, versions.count > 1 {
							NavigationLink("Versioni precedenti") {
								VersionHistoryView(sourceURL: sourceURL, source: source, app: app, versions: versions)
									.navigationTitle("Versioni")
							}
							.font(.subheadline)
						}
					}
				}
				
				_information()
				_signingOptions()
			}
			.padding(20)
		}
		.background(Color(uiColor: .systemBackground))
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			NBToolbarButton(
				systemImage: "square.and.arrow.up",
				placement: .topBarTrailing
			) {
				let sharedString = """
				\(app.currentName) - \(app.currentVersion ?? "0")
				---
				\(source.website?.absoluteString ?? source.name ?? "")
				"""
				UIActivityViewController.show(activityItems: [sharedString])
			}
		}
		.fullScreenCover(isPresented: $_isScreenshotPreviewPresented) {
			ScreenshotPreviewView(
				screenshotURLs: _screenshotList,
				initialIndex: _selectedScreenshotIndex
			)
		}
	}
	
	var standardIcon: some View {
		Image("App_Unknown").appIconStyle(size: 111, isCircle: false)
	}
}

// MARK: - SourceAppsDetailView (Extension): Builders
extension SourceAppsDetailView {
	private func _top() -> some View {
		HStack(alignment: .top, spacing: 16) {
			if let iconURL = app.iconURL {
				LazyImage(url: iconURL) { state in
					if let image = state.image {
						image.appIconStyle(size: 111, isCircle: false)
					} else {
						standardIcon
					}
				}
				.frame(width: 111, height: 111)
			} else {
				standardIcon
			}
			
			VStack(alignment: .leading, spacing: 3) {
				Text(app.currentName)
					.font(.title2.bold())
					.lineLimit(2)
				if let id = app.id {
					Text(id)
						.font(.subheadline)
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
				if let name = source.name {
					Text("Dalla repo: \(name)")
						.font(.footnote.weight(.semibold))
						.foregroundStyle(Color.accentColor)
				}
				SigilloGetButton(
					app: app,
					repository: source,
					sourceURL: sourceURL,
					title: "FIRMA E INSTALLA",
					prominent: true,
					choices: _choices
				)
				.padding(.top, 6)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
	}
	
	private func _stats() -> some View {
		let size: Int64? = app.size ?? app.currentAppVersion?.size.map { Int64($0) }
		let minOS = app.currentAppVersion?.minOSVersion?.description
		return VStack(spacing: 12) {
			Divider()
			HStack {
				_stat("VERSIONE", app.currentVersion ?? "–")
				Divider()
				_stat("PESO", size?.formattedByteCount ?? "–")
				Divider()
				_stat("IOS MINIMO", minOS ?? "–")
			}
			.frame(height: 46)
			Divider()
		}
	}
	
	private func _stat(_ title: String, _ value: String) -> some View {
		VStack(spacing: 4) {
			Text(title)
				.font(.caption2.weight(.semibold))
				.foregroundStyle(.secondary)
			Text(value)
				.font(.title3.bold())
				.lineLimit(1)
				.minimumScaleFactor(0.6)
		}
		.frame(maxWidth: .infinity)
	}
	
	private func _information() -> some View {
		VStack(alignment: .leading, spacing: 0) {
			Text("Informazioni").font(.title3.bold())
			if let developer = app.developer {
				SigilloInfoLine(title: "Sviluppatore", value: developer)
			}
			if let category = app.category {
				SigilloInfoLine(title: "Categoria", value: category.capitalized)
			}
			if let name = source.name {
				SigilloInfoLine(title: "Repository", value: name)
			}
			if let date = app.currentDate?.date {
				SigilloInfoLine(
					title: "Aggiornata il",
					value: DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .none)
				)
			}
			if let permissions = app.appPermissions?.privacy, !permissions.isEmpty {
				SigilloInfoLine(title: "Permessi richiesti", value: permissions.map(\.name).joined(separator: ", "))
			}
		}
	}
	
	private func _signingOptions() -> some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Opzioni di firma").font(.title3.bold())
			VStack(spacing: 0) {
				HStack {
					Text("Certificato")
					Spacer()
					if _certificates.isEmpty {
						Text("Nessuno").foregroundStyle(.secondary)
					} else {
						Picker("Certificato", selection: Binding(
							get: { _certificate ?? _storedSelectedCert },
							set: { _certificate = $0 }
						)) {
							ForEach(Array(_certificates.enumerated()), id: \.offset) { index, cert in
								Text(cert.nickname ?? Storage.shared.getProvisionFileDecoded(for: cert)?.Name ?? "Certificato \(index + 1)")
									.tag(index)
							}
						}
						.labelsHidden()
					}
				}
				.frame(minHeight: 50)
				Divider()
				Toggle("Mantieni Dynamic Island", isOn: $_keepExtensions)
					.frame(minHeight: 50)
				Divider()
				Toggle("Cambia nome o icona", isOn: $_customize)
					.frame(minHeight: 50)
				Divider()
				Toggle("Installa come copia separata", isOn: $_separateCopy)
					.frame(minHeight: 50)
			}
			.tint(.green)
			.font(.subheadline)
			.padding(.horizontal, 16)
			.background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
			Text("Dynamic Island: se la spegni, l'app viene installata senza le sue estensioni (widget e attività in tempo reale).")
				.font(.footnote)
				.foregroundStyle(.secondary)
		}
	}
	
	@ViewBuilder
	private func _screenshots(screenshotURLs: [URL]) -> some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(spacing: 12) {
				ForEach(screenshotURLs.indices, id: \.self) { index in
					let url = screenshotURLs[index]
					LazyImage(url: url) { state in
						if let image = state.image {
							image
								.resizable()
								.aspectRatio(contentMode: .fit)
								.frame(
									maxWidth: UIScreen.main.bounds.width - 32,
									maxHeight: 400
								)
								.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
								.overlay {
									RoundedRectangle(cornerRadius: 16, style: .continuous)
										.strokeBorder(.gray.opacity(0.3), lineWidth: 1)
								}
								.onTapGesture {
									_selectedScreenshotIndex = index
									_isScreenshotPreviewPresented = true
								}
						}
					}
				}
			}
			.padding(.horizontal)
			.compatScrollTargetLayout()
		}
		.compatScrollTargetBehavior()
		.padding(.horizontal, -16)
	}
}
