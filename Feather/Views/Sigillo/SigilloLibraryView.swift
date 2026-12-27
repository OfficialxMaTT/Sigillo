//
//  SigilloLibraryView.swift
//  Sigillo
//

import SwiftUI
import CoreData
import AltSourceKit
import NimbleViews
import NimbleExtensions

struct SigilloLibraryView: View {
	@ObservedObject private var updates = UpdateManager.shared
	@ObservedObject private var viewModel = SourcesViewModel.shared
	@ObservedObject private var flow = SigilloFlow.shared
	@ObservedObject private var downloads = DownloadManager.shared
	
	@State private var _info: AnyApp?
	@State private var _signing: AnyApp?
	@State private var _install: AnyApp?
	@State private var _toDelete: AnyApp?
	@State private var _isDeleting = false
	@State private var _isImporting = false
	@State private var _isAskingURL = false
	@State private var _isManaging = false
	@State private var _url = ""
	
	@FetchRequest(
		entity: Signed.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
		animation: .snappy
	) private var _signedApps: FetchedResults<Signed>
	
	@FetchRequest(
		entity: Imported.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)],
		animation: .snappy
	) private var _importedApps: FetchedResults<Imported>
	
	private var _installed: [Signed] {
		SigilloLibrary.latest(Array(_signedApps))
	}
	
	var body: some View {
		let installed = _installed
		let pending = installed.compactMap { app in
			updates.update(for: app).map { (app, $0) }
		}
		
		NBNavigationView("Libreria") {
			SigilloScreen(title: "Libreria") {
				if !pending.isEmpty {
					_updatesCard(pending)
				}
				if !installed.isEmpty {
					_installedCard(installed)
				}
				if !_importedApps.isEmpty {
					_importedCard()
				}
				if installed.isEmpty, _importedApps.isEmpty {
					Text("Nessuna app. Tocca + per importare un file IPA, oppure scegline una dalla Home.")
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
						.frame(maxWidth: .infinity)
						.padding(.top, 60)
				} else {
					Button("Gestisci tutti i file") {
						_isManaging = true
					}
					.font(.subheadline)
					.frame(maxWidth: .infinity)
				}
			}
			.toolbar {
				ToolbarItem(placement: .topBarTrailing) {
					Menu {
						Button("Importa da File", systemImage: "folder") { _isImporting = true }
						Button("Importa da un indirizzo", systemImage: "globe") { _isAskingURL = true }
					} label: {
						Image(systemName: "plus")
					}
					.accessibilityLabel("Importa un file IPA")
				}
			}
			.refreshable {
				await SigilloNotifications.checkUpdates()
			}
		}
		.sheet(item: $_info) { app in
			LibraryInfoView(app: app.base)
		}
		.sheet(item: $_install) { app in
			InstallPreviewView(app: app.base, isSharing: app.archive)
				.presentationDetents([.height(200)])
				.presentationDragIndicator(.visible)
		}
		.fullScreenCover(item: $_signing) { app in
			SigningView(app: app.base)
		}
		.sheet(isPresented: $_isManaging) {
			LibraryView()
		}
		.sheet(isPresented: $_isImporting) {
			FileImporterRepresentableView(
				allowedContentTypes: [.ipa, .tipa],
				allowsMultipleSelection: true,
				onDocumentsPicked: { urls in
					for url in urls {
						let id = "FeatherManualDownload_\(UUID().uuidString)"
						let dl = DownloadManager.shared.startArchive(from: url, id: id)
						try? DownloadManager.shared.handlePachageFile(url: url, dl: dl)
					}
				}
			)
			.ignoresSafeArea()
		}
		.alert("Importa da un indirizzo", isPresented: $_isAskingURL) {
			TextField("Indirizzo", text: $_url)
				.textInputAutocapitalization(.never)
			Button("Annulla", role: .cancel) { _url = "" }
			Button("OK") {
				if let url = URL(string: _url) {
					_ = DownloadManager.shared.startDownload(from: url, id: "FeatherManualDownload_\(UUID().uuidString)")
				}
				_url = ""
			}
		}
		.confirmationDialog("Eliminare dalla libreria?", isPresented: $_isDeleting, titleVisibility: .visible) {
			Button("Elimina", role: .destructive) {
				if let app = _toDelete {
					_delete(app.base)
				}
			}
			Button("Annulla", role: .cancel) {}
		}
		.onReceive(NotificationCenter.default.publisher(for: Notification.Name("Feather.installApp"))) { _ in
			if !_isManaging, let latest = _signedApps.first {
				_install = AnyApp(base: latest)
			}
		}
	}
	
	// MARK: Cards
	private func _updatesCard(_ pending: [(Signed, AppUpdate)]) -> some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack {
				Text("Aggiornamenti").font(.title3.bold())
				Spacer()
				if pending.count > 1 {
					Button {
						for (app, update) in pending {
							flow.update(update, replacing: app)
						}
					} label: {
						SigilloPill(title: "Aggiorna tutto", prominent: true)
					}
					.buttonStyle(.borderless)
				}
			}
			ForEach(pending, id: \.1.id) { app, update in
				VStack(alignment: .leading, spacing: 8) {
					HStack(spacing: 12) {
						FRAppIconView(app: app, size: 54)
						VStack(alignment: .leading, spacing: 2) {
							Text(app.name ?? update.appName).font(.headline).lineLimit(1)
							Text("\(update.localVersion ?? "?") → \(update.remoteVersion)")
								.font(.footnote)
								.foregroundStyle(.secondary)
						}
						Spacer()
						if flow.isBusy("FeatherManualDownload_Update_\(update.localUUID)") || flow.isBusy(app.uuid ?? "") {
							ProgressView()
						} else {
							Button {
								flow.update(update, replacing: app)
							} label: {
								SigilloPill(title: "AGGIORNA")
							}
							.buttonStyle(.borderless)
						}
					}
					if let notes = _notes(for: update) {
						Text(notes)
							.font(.footnote)
							.foregroundStyle(.secondary)
							.lineLimit(4)
					}
				}
			}
		}
		.sigilloCard()
	}
	
	private func _installedCard(_ apps: [Signed]) -> some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Installate").font(.title3.bold())
			ForEach(apps, id: \.objectID) { app in
				HStack(spacing: 12) {
					FRAppIconView(app: app, size: 54)
					VStack(alignment: .leading, spacing: 2) {
						Text(app.name ?? "App").font(.headline).lineLimit(1)
						Text(_expiry(app))
							.font(.footnote)
							.foregroundStyle(.secondary)
					}
					Spacer()
					if flow.isBusy(app.uuid ?? "") {
						ProgressView()
					} else {
						Button {
							flow.renew(app)
						} label: {
							SigilloPill(title: "RINNOVA")
						}
						.buttonStyle(.borderless)
					}
					_menu(app)
				}
			}
		}
		.sigilloCard()
	}
	
	private func _importedCard() -> some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Da firmare").font(.title3.bold())
			ForEach(Array(_importedApps), id: \.objectID) { app in
				HStack(spacing: 12) {
					FRAppIconView(app: app, size: 54)
					VStack(alignment: .leading, spacing: 2) {
						Text(app.name ?? "App").font(.headline).lineLimit(1)
						Text(app.version.map { "Versione \($0)" } ?? "")
							.font(.footnote)
							.foregroundStyle(.secondary)
					}
					Spacer()
					Button {
						_signing = AnyApp(base: app)
					} label: {
						SigilloPill(title: "FIRMA")
					}
					.buttonStyle(.borderless)
					_menu(app)
				}
			}
		}
		.sigilloCard()
	}
	
	private func _menu(_ app: AppInfoPresentable) -> some View {
		Menu {
			if app.isSigned {
				if let id = app.identifier {
					Button("Apri", systemImage: "app.badge.checkmark") { UIApplication.openApp(with: id) }
				}
				if !Storage.shared.isStripped(app) {
				Button("Installa", systemImage: "square.and.arrow.down") { _install = AnyApp(base: app) }
				Button("Firma con opzioni", systemImage: "signature") { _signing = AnyApp(base: app) }
				Button("Esporta IPA", systemImage: "square.and.arrow.up") { _install = AnyApp(base: app, archive: true) }
				}
			}
			Button("Informazioni", systemImage: "info.circle") { _info = AnyApp(base: app) }
			Button("Elimina", systemImage: "trash", role: .destructive) {
				_toDelete = AnyApp(base: app)
				_isDeleting = true
			}
		} label: {
			Image(systemName: "ellipsis")
				.frame(width: 30, height: 44)
		}
	}
	
	// MARK: Helpers
	
	/// elimina anche le vecchie copie firmate della stessa app
	private func _delete(_ app: AppInfoPresentable) {
		if app.isSigned, let id = app.identifier {
			for old in _signedApps.filter({ $0.identifier == id }) {
				Storage.shared.deleteApp(for: old)
			}
		} else {
			Storage.shared.deleteApp(for: app)
		}
	}
	
	private func _expiry(_ app: Signed) -> String {
		guard let date = app.certificate?.expiration else { return app.version.map { "Versione \($0)" } ?? "" }
		let days = Int((date.timeIntervalSinceNow / 86400).rounded(.down))
		if date < Date() { return "Scaduta" }
		if days == 0 { return "Scade oggi" }
		return days == 1 ? "Scade tra 1 giorno" : "Scade tra \(days) giorni"
	}
	
	private func _notes(for update: AppUpdate) -> String? {
		for (source, repository) in viewModel.sources where source.sourceURL == update.sourceURL {
			if let app = repository.apps.first(where: { $0.id == update.bundleIdentifier }) {
				return app.currentAppVersion?.localizedDescription ?? app.versionDescription
			}
		}
		return nil
	}
}
