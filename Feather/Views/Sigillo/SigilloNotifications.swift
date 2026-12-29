//
//  SigilloNotifications.swift
//  Sigillo
//

import Foundation
import NimbleExtensions
import UserNotifications
import BackgroundTasks
import CoreData
import Combine

enum SigilloSettingsKey {
	static let deleteAfterInstall = "Sigillo.deleteAfterInstall"
	static let notifyUpdates = "Sigillo.notifyUpdates"
	static let notifyExpiry = "Sigillo.notifyExpiry"
	static let notified = "Sigillo.notifiedUpdates"
}

enum SigilloLibrary {
	/// una sola voce per app: l'ultima firmata
	static func latest(_ apps: [Signed]) -> [Signed] {
		var seen = Set<String>()
		return apps
			.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
			.filter { seen.insert($0.identifier ?? $0.uuid ?? "").inserted }
	}
	
	static func allSigned() -> [Signed] {
		let request: NSFetchRequest<Signed> = Signed.fetchRequest()
		return latest((try? Storage.shared.context.fetch(request)) ?? [])
	}
}

enum SigilloNotifications {
	static let refreshIdentifier = "com.officialxmatt.sigillo.refresh"
	
	private static var _center: UNUserNotificationCenter { .current() }
	
	static func isOn(_ key: String) -> Bool {
		UserDefaults.standard.object(forKey: key) as? Bool ?? true
	}
	
	private static func _allowed() async -> Bool {
		(try? await _center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
	}
	
	/// controlla le repo e avvisa solo per le versioni non ancora segnalate
	@MainActor
	static func checkUpdates() async {
		let request: NSFetchRequest<AltSource> = AltSource.fetchRequest()
		let sources = (try? Storage.shared.context.fetch(request)) ?? []
		let apps = SigilloLibrary.allSigned()
		guard !sources.isEmpty, !apps.isEmpty else { return }
		
		await UpdateManager.shared.checkForUpdates(sources: sources, localApps: apps)
		
		guard isOn(SigilloSettingsKey.notifyUpdates) else { return }
		var notified = Set(UserDefaults.standard.stringArray(forKey: SigilloSettingsKey.notified) ?? [])
		let fresh = apps.compactMap { UpdateManager.shared.update(for: $0) }
			.filter { !notified.contains("\($0.repositoryName)|\($0.bundleIdentifier)|\($0.remoteVersion)") }
		guard !fresh.isEmpty, await _allowed() else { return }
		
		for update in fresh {
			let content = UNMutableNotificationContent()
			content.title = "Aggiornamento disponibile"
			content.body = "\(update.appName) \(update.remoteVersion) · dalla repo \(update.repositoryName)"
			content.sound = .default
			try? await _center.add(UNNotificationRequest(identifier: "update.\(update.bundleIdentifier)", content: content, trigger: nil))
			notified.insert("\(update.repositoryName)|\(update.bundleIdentifier)|\(update.remoteVersion)")
		}
		UserDefaults.standard.set(Array(notified), forKey: SigilloSettingsKey.notified)
	}
	
	/// promemoria 3 giorni prima della scadenza di ogni certificato
	@MainActor
	static func scheduleExpiry() async {
		let pending = await _center.pendingNotificationRequests()
		_center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("expiry.") })
		
		guard isOn(SigilloSettingsKey.notifyExpiry) else { return }
		let certificates = Storage.shared.getAllCertificates().filter {
			($0.expiration ?? .distantPast).timeIntervalSinceNow > 3 * 86400
		}
		guard !certificates.isEmpty, await _allowed() else { return }
		
		for certificate in certificates {
			guard let expiration = certificate.expiration, let uuid = certificate.uuid else { continue }
			let content = UNMutableNotificationContent()
			content.title = "Certificato in scadenza"
			content.body = "Scade tra 3 giorni: rinnova le app firmate con \(certificate.nickname ?? "il tuo certificato")."
			content.sound = .default
			let date = expiration.addingTimeInterval(-3 * 86400)
			let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
			let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
			try? await _center.add(UNNotificationRequest(identifier: "expiry.\(uuid)", content: content, trigger: trigger))
		}
	}
	
	static func scheduleBackgroundCheck() {
		let request = BGAppRefreshTaskRequest(identifier: refreshIdentifier)
		request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
		try? BGTaskScheduler.shared.submit(request)
	}
}

// MARK: - Badge

/// numero di aggiornamenti mostrato sulla scheda Libreria
@MainActor
final class SigilloBadge: ObservableObject {
	static let shared = SigilloBadge()
	
	@Published private(set) var count = 0
	private var _observer: AnyCancellable?
	
	private init() {
		_observer = UpdateManager.shared.$updates
			.receive(on: DispatchQueue.main)
			.sink { [weak self] updates in
				Task { @MainActor in
					self?.count = SigilloLibrary.allSigned()
						.filter { updates[$0.uuid ?? ""] != nil }
						.count
				}
			}
	}
}
