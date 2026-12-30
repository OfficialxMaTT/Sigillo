//
//  SigilloFlow.swift
//  Sigillo
//
//  Scarica, firma e installa con un solo tocco.
//

import SwiftUI
import NimbleExtensions
import Combine
import CoreData
import AltSourceKit
import NimbleViews

// MARK: - Options
struct SigilloSignChoices {
	var certificateIndex: Int?
	var keepExtensions = true
	var separateCopy = false
	/// apre la schermata di firma completa (nome, icona, ecc.)
	var customize = false
}

// MARK: - Flow
@MainActor
final class SigilloFlow: ObservableObject {
	static let shared = SigilloFlow()
	
	private struct Job {
		let key: String
		let download: Download
		let choices: SigilloSignChoices
		/// app firmata che verrà sostituita (aggiornamento)
		let replacing: Signed?
	}
	
	/// chiavi (id download) delle app in lavorazione
	@Published private(set) var signing: Set<String> = []
	@Published var installing: AnyApp?
	@Published var customizing: AnyApp?
	/// file ricevuto da un'altra app (es. Telegram)
	@Published var importing = false
	@Published var received: AnyApp?
	
	private var _jobs: [Job] = []
	private var _customizeStarted = Date.distantFuture
	private var _customized: AppInfoPresentable?
	/// file già presi in carico, per non importarli due volte
	private var _handled: [String: Date] = [:]
	
	private init() {}
	
	var isSigningShared: Bool {
		signing.contains { $0.hasPrefix("shared_") }
	}
	
	// MARK: Entry points
	
	/// Scarica l'app da una repo, poi la firma e la installa
	func get(
		_ app: ASRepository.App,
		repository: ASRepository,
		sourceURL: URL?,
		choices: SigilloSignChoices = .init()
	) {
		guard let url = app.currentDownloadUrl else { return }
		guard _hasCertificate(choices) else { return }
		SigilloVariant.remember(app.subtitle, for: url)
		_download(
			url: url,
			key: app.currentUniqueId,
			provenance: SourceAppProvenance(sourceURL: sourceURL, repository: repository, app: app),
			choices: choices,
			replacing: choices.customize || choices.separateCopy ? nil : _outdated(url, sourceURL: sourceURL)
		)
	}
	
	/// l'app installata di cui questo download è un aggiornamento proposto
	private func _outdated(_ url: URL, sourceURL: URL?) -> Signed? {
		SigilloLibrary.allSigned().first { app in
			guard let update = UpdateManager.shared.update(for: app), update.sourceURL == sourceURL else { return false }
			return update.proposals.contains { $0.downloadURL == url }
		}
	}
	
	/// Scarica la nuova versione e la installa sopra la vecchia
	func update(_ update: AppUpdate, replacing app: Signed) {
		guard _hasCertificate(.init()) else { return }
		SigilloVariant.remember(
			update.proposals.first { $0.downloadURL == update.downloadURL }?.subtitle,
			for: update.downloadURL
		)
		_download(
			url: update.downloadURL,
			key: "FeatherManualDownload_Update_\(update.localUUID)",
			provenance: update.sourceProvenance,
			choices: .init(),
			replacing: app
		)
	}
	
	/// Firma di nuovo un'app già firmata e la reinstalla
	func renew(_ app: Signed) {
		guard _hasCertificate(.init()) else { return }
		// i file sono stati eliminati: li riscarica dalla repo
		if Storage.shared.isStripped(app) {
			guard
				let data = Storage.shared.sourceMetadata(for: app),
				let repositoryURL = data.sourceRepositoryURL,
				let identifier = data.sourceAppIdentifier,
				let url = data.sourceAppDownloadURL
			else {
				_alert("File non più presenti", "Scarica o condividi di nuovo l'IPA, poi firmala e installala.")
				return
			}
			_download(
				url: url,
				key: app.uuid ?? "",
				provenance: SourceAppProvenance(
					sourceRepositoryURL: repositoryURL,
					sourceRepositoryIdentifier: data.sourceRepositoryIdentifier,
					sourceRepositoryName: data.sourceRepositoryName,
					sourceAppIdentifier: identifier,
					sourceAppName: data.sourceAppName,
					sourceAppVersion: data.sourceAppVersion,
					sourceAppVersionDate: data.sourceAppVersionDate,
					sourceAppDownloadURL: url
				),
				choices: .init(),
				replacing: app
			)
			return
		}
		_sign(app, key: app.uuid ?? "", choices: .init(), replacing: app)
	}
	
	func isBusy(_ key: String) -> Bool {
		signing.contains(key) || _jobs.contains { $0.key == key }
	}
	
	/// dopo la schermata di firma completa, propone l'installazione
	func customizeFinished() {
		let request: NSFetchRequest<Signed> = Signed.fetchRequest()
		request.sortDescriptors = [NSSortDescriptor(keyPath: \Signed.date, ascending: false)]
		let started = _customizeStarted
		let source = _customized
		_customizeStarted = .distantFuture
		_customized = nil
		guard
			let new = (try? Storage.shared.context.fetch(request))?.first,
			(new.date ?? .distantPast) >= started
		else { return }
		if _deleteAfterInstall, let source, !OptionsManager.shared.options.post_deleteAppAfterSigned {
			Storage.shared.deleteApp(for: source)
		}
		guard !OptionsManager.shared.options.post_installAppAfterSigned else { return }
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
			self.installing = AnyApp(base: new)
		}
	}
	
	// MARK: Downloads
	
	/// chiamata quando un download è stato scaricato e importato (o no)
	func downloadImported(_ download: Download, error: Error?) {
		guard let index = _jobs.firstIndex(where: { $0.download === download }) else { return }
		objectWillChange.send()
		let job = _jobs.remove(at: index)
		
		guard error == nil, let app = _imported(download.importedUUID) else {
			_alert("Importazione non riuscita", error?.localizedDescription ?? "Il file scaricato non è un'app valida.")
			return
		}
		
		if job.choices.customize {
			_customizeStarted = Date()
			_customized = app
			customizing = AnyApp(base: app)
		} else {
			_sign(app, key: job.key, choices: job.choices, replacing: job.replacing)
		}
	}
	
	/// download annullato o fallito
	func downloadEnded(_ download: Download, error: Error? = nil) {
		guard let index = _jobs.firstIndex(where: { $0.download === download }) else { return }
		objectWillChange.send()
		_jobs.remove(at: index)
		if let error {
			_alert("Download non riuscito", error.localizedDescription)
		}
	}
	
	// MARK: Shared files
	
	/// riceve un IPA condiviso da un'altra app
	func receive(_ url: URL) {
		let path = url.resolvingSymlinksInPath().path
		if let date = _handled[path], Date().timeIntervalSince(date) < 10 { return }
		_handled[path] = Date()
		
		guard url.isFileURL else {
			_alert("Contenuto non riconosciuto", "Sigillo ha ricevuto un collegamento, non un file:\n\(url.absoluteString)")
			return
		}
		
		let scoped = url.startAccessingSecurityScopedResource()
		defer { if scoped { url.stopAccessingSecurityScopedResource() } }
		
		let fileManager = FileManager.default
		let folder = fileManager.temporaryDirectory
			.appendingPathComponent("SigilloShared_\(UUID().uuidString)", isDirectory: true)
		let type = url.pathExtension.lowercased()
		let file = folder.appendingPathComponent(
			type == "ipa" || type == "tipa"
			? url.deletingPathExtension().lastPathComponent + "." + type
			: url.lastPathComponent + ".ipa"
		)
		
		do {
			try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
			try fileManager.copyItem(at: url, to: file)
			// senza estensione .ipa si accetta solo un archivio zip
			if type != "ipa", type != "tipa" {
				let handle = try FileHandle(forReadingFrom: file)
				let start = try handle.read(upToCount: 2)
				try handle.close()
				if start != Data("PK".utf8) {
					try? fileManager.removeItem(at: folder)
					_alert("File non riconosciuto", "\(url.lastPathComponent) non è un'IPA.")
					return
				}
			}
		} catch {
			_alert("Importazione non riuscita", "\(url.lastPathComponent)\n\(error.localizedDescription)")
			return
		}
		
		// la copia che iOS lascia in Inbox non serve più
		if url.deletingLastPathComponent().lastPathComponent.hasSuffix("Inbox") {
			try? fileManager.removeItem(at: url)
		}
		
		importing = true
		let download = Download(id: "Sigillo_shared", url: file)
		FR.handlePackageFile(file, download: download) { error in
			Task { @MainActor in
				try? fileManager.removeItem(at: folder)
				self.importing = false
				guard error == nil, let app = self._imported(download.importedUUID) else {
					self._alert("Importazione non riuscita", error?.localizedDescription ?? "Il file non è un'app valida.")
					return
				}
				self.received = AnyApp(base: app)
			}
		}
	}
	
	/// recupera le IPA lasciate da iOS nelle cartelle di arrivo
	func scanInbox() {
		let fileManager = FileManager.default
		var folders = [URL.documentsDirectory.appendingPathComponent("Inbox", isDirectory: true)]
		let temporary = (try? fileManager.contentsOfDirectory(at: fileManager.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
		folders += temporary.filter { $0.lastPathComponent.hasSuffix("-Inbox") }
		
		for folder in folders {
			let files = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
			for file in files where ["ipa", "tipa"].contains(file.pathExtension.lowercased()) {
				receive(file)
			}
		}
	}
	
	func signReceived(_ app: AppInfoPresentable) {
		received = nil
		guard _hasCertificate(.init()) else { return }
		_sign(app, key: "shared_\(app.uuid ?? "")", choices: .init(), replacing: nil)
	}
	
	// MARK: Internals
	
	private var _deleteAfterInstall: Bool {
		UserDefaults.standard.bool(forKey: SigilloSettingsKey.deleteAfterInstall)
	}
	
	private func _imported(_ uuid: String?) -> Imported? {
		guard let uuid else { return nil }
		let request: NSFetchRequest<Imported> = Imported.fetchRequest()
		request.predicate = NSPredicate(format: "uuid == %@", uuid)
		request.fetchLimit = 1
		return (try? Storage.shared.context.fetch(request))?.first
	}
	
	private func _alert(_ title: String, _ message: String) {
		// all'avvio la finestra può non essere ancora pronta
		guard UIApplication.topViewController() != nil else {
			DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
				self._alert(title, message)
			}
			return
		}
		UIAlertController.showAlertWithOk(title: title, message: message)
	}
	
	private func _download(
		url: URL,
		key: String,
		provenance: SourceAppProvenance?,
		choices: SigilloSignChoices,
		replacing: Signed?
	) {
		guard !isBusy(key) else { return }
		objectWillChange.send()
		let download = DownloadManager.shared.startDownload(from: url, id: key, sourceProvenance: provenance)
		_jobs.append(Job(key: key, download: download, choices: choices, replacing: replacing))
	}
	
	private func _certificate(_ choices: SigilloSignChoices) -> CertificatePair? {
		let index = choices.certificateIndex ?? UserDefaults.standard.integer(forKey: "feather.selectedCert")
		let all = Storage.shared.getAllCertificates()
		return all.indices.contains(index) ? all[index] : nil
	}
	
	private func _hasCertificate(_ choices: SigilloSignChoices) -> Bool {
		if choices.customize || _certificate(choices) != nil { return true }
		UIAlertController.showAlertWithOk(
			title: "Nessun certificato",
			message: "Aggiungi il tuo certificato nella scheda Certificati, poi riprova."
		)
		return false
	}
	
	private func _sign(
		_ app: AppInfoPresentable,
		key: String,
		choices: SigilloSignChoices,
		replacing: Signed?
	) {
		let certificate = _certificate(choices)
		let manager = OptionsManager.shared.options
		var options = manager
		
		if let identifier = app.identifier {
			if manager.ppqProtection, certificate?.ppQCheck == true {
				options.appIdentifier = "\(identifier).\(manager.ppqString)"
			}
			if let custom = options.identifiers[identifier] {
				options.appIdentifier = custom
			}
			if choices.separateCopy {
				options.appIdentifier = "\(identifier).copia"
			}
		}
		if let name = app.name, let custom = options.displayNames[name] {
			options.appName = custom
		}
		// stesso identificativo di quella installata, così si aggiorna sopra
		if let old = replacing?.identifier {
			options.appIdentifier = old == app.identifier ? nil : old
		}
		if !choices.keepExtensions {
			options.removeFiles.append("PlugIns")
		}
		
		let started = Date()
		signing.insert(key)
		
		FR.signPackageFile(app, using: options, icon: nil, certificate: certificate) { [weak self] error in
			Task { @MainActor in
				guard let self else { return }
				self.signing.remove(key)
				
				if let error {
					UIAlertController.showAlertWithOk(title: "Firma non riuscita", message: error.localizedDescription)
					return
				}
				
				let request: NSFetchRequest<Signed> = Signed.fetchRequest()
				request.sortDescriptors = [NSSortDescriptor(keyPath: \Signed.date, ascending: false)]
				guard
					let new = (try? Storage.shared.context.fetch(request))?.first,
					(new.date ?? .distantPast) >= started
				else { return }
				
				if options.post_deleteAppAfterSigned || self._deleteAfterInstall, !app.isSigned {
					Storage.shared.deleteApp(for: app)
				}
				if let replacing {
					Storage.shared.deleteApp(for: replacing)
					Task { await SigilloNotifications.checkUpdates() }
				}
				self.installing = AnyApp(base: new)
			}
		}
	}
}

// MARK: - Presentation
struct SigilloFlowPresenter: ViewModifier {
	@ObservedObject private var flow = SigilloFlow.shared
	
	func body(content: Content) -> some View {
		content
			.sheet(item: $flow.installing) { app in
				InstallPreviewView(app: app.base, isSharing: false)
					.presentationDetents([.height(200)])
					.presentationDragIndicator(.visible)
			}
			.overlay {
				if flow.importing || flow.isSigningShared {
					VStack(spacing: 12) {
						ProgressView()
						Text(flow.importing ? "Importazione in corso…" : "Firma in corso…")
							.font(.headline)
					}
					.padding(24)
					.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
				}
			}
			.background(
				Color.clear.sheet(item: $flow.received) { app in
					SigilloReceivedView(app: app.base)
						.presentationDetents([.height(280)])
						.presentationDragIndicator(.visible)
				}
			)
			.background(
				Color.clear.fullScreenCover(item: $flow.customizing, onDismiss: { flow.customizeFinished() }) { app in
					SigningView(app: app.base)
						.environment(\.managedObjectContext, Storage.shared.context)
				}
			)
	}
}

// MARK: - Received file
struct SigilloReceivedView: View {
	let app: AppInfoPresentable
	
	var body: some View {
		VStack(spacing: 16) {
			HStack(spacing: 14) {
				FRAppIconView(app: app, size: 64)
				VStack(alignment: .leading, spacing: 2) {
					Text(app.name ?? "App").font(.title3.bold()).lineLimit(1)
					if let version = app.version {
						Text("Versione \(version)")
							.font(.footnote)
							.foregroundStyle(.secondary)
					}
				}
				Spacer()
			}
			Button {
				SigilloFlow.shared.signReceived(app)
			} label: {
				Text("Firma e installa")
					.font(.headline)
					.frame(maxWidth: .infinity, minHeight: 36)
			}
			.buttonStyle(.borderedProminent)
			Button("Solo in Libreria") {
				SigilloFlow.shared.received = nil
			}
		}
		.padding(24)
	}
}

// MARK: - Button
struct SigilloGetButton: View {
	@ObservedObject var flow = SigilloFlow.shared
	@ObservedObject var downloads = DownloadManager.shared
	
	let app: ASRepository.App
	let repository: ASRepository
	let sourceURL: URL?
	var title = "FIRMA"
	var prominent = false
	var choices = SigilloSignChoices()
	
	var body: some View {
		let key = app.currentUniqueId
		if flow.isBusy(key) || downloads.getDownload(by: key) != nil {
			ProgressView()
				.frame(width: 76, height: prominent ? 44 : 34)
		} else {
			Button {
				flow.get(app, repository: repository, sourceURL: sourceURL, choices: choices)
			} label: {
				SigilloPill(title: title, prominent: prominent)
			}
			.buttonStyle(.borderless)
			.disabled(app.currentDownloadUrl == nil)
		}
	}
}
