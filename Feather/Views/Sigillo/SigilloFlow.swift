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
		let url: URL
		let started: Date
		let choices: SigilloSignChoices
		/// app firmata che verrà sostituita (aggiornamento)
		let replacing: Signed?
	}
	
	/// chiavi (id download) delle app in lavorazione
	@Published private(set) var signing: Set<String> = []
	@Published var installing: AnyApp?
	@Published var customizing: AnyApp?
	
	private var _jobs: [Job] = []
	private var _customizeStarted = Date.distantFuture
	private var _observer: AnyCancellable?
	
	private init() {
		_observer = DownloadManager.shared.$downloads
			.receive(on: DispatchQueue.main)
			.sink { [weak self] _ in
				Task { @MainActor in
					self?._downloadsChanged()
				}
			}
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
		_download(
			url: url,
			key: app.currentUniqueId,
			provenance: SourceAppProvenance(sourceURL: sourceURL, repository: repository, app: app),
			choices: choices,
			replacing: nil
		)
	}
	
	/// Scarica la nuova versione e la installa sopra la vecchia
	func update(_ update: AppUpdate, replacing app: Signed) {
		guard _hasCertificate(.init()) else { return }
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
		_customizeStarted = .distantFuture
		guard
			!OptionsManager.shared.options.post_installAppAfterSigned,
			let new = (try? Storage.shared.context.fetch(request))?.first,
			(new.date ?? .distantPast) >= started
		else { return }
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
			self.installing = AnyApp(base: new)
		}
	}
	
	// MARK: Internals
	
	private func _download(
		url: URL,
		key: String,
		provenance: SourceAppProvenance?,
		choices: SigilloSignChoices,
		replacing: Signed?
	) {
		guard !isBusy(key) else { return }
		objectWillChange.send()
		_jobs.append(Job(key: key, url: url, started: Date(), choices: choices, replacing: replacing))
		_ = DownloadManager.shared.startDownload(from: url, id: key, sourceProvenance: provenance)
	}
	
	private func _downloadsChanged() {
		let finished = _jobs.filter { job in
			// si guarda la lista attuale: l'avviso può arrivare in ritardo
			!DownloadManager.shared.downloads.contains { $0.url == job.url }
		}
		guard !finished.isEmpty else { return }
		
		objectWillChange.send()
		_jobs.removeAll { job in finished.contains { $0.key == job.key } }
		
		let request: NSFetchRequest<Imported> = Imported.fetchRequest()
		request.sortDescriptors = [NSSortDescriptor(keyPath: \Imported.date, ascending: false)]
		let imported = (try? Storage.shared.context.fetch(request)) ?? []
		
		for job in finished {
			// se il download è stato annullato o è fallito non c'è nulla da firmare
			guard let app = imported.first(where: {
				($0.date ?? .distantPast) >= job.started &&
				Storage.shared.sourceMetadata(for: $0.uuid ?? "")?.sourceAppDownloadURL == job.url
			}) else { continue }
			
			if job.choices.customize {
				_customizeStarted = Date()
				customizing = AnyApp(base: app)
			} else {
				_sign(app, key: job.key, choices: job.choices, replacing: job.replacing)
			}
		}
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
				
				if options.post_deleteAppAfterSigned, !app.isSigned {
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
			.background(
				Color.clear.fullScreenCover(item: $flow.customizing, onDismiss: { flow.customizeFinished() }) { app in
					SigningView(app: app.base)
						.environment(\.managedObjectContext, Storage.shared.context)
				}
			)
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
