//
//  Storage+Shared.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import CoreData

// MARK: - Class extension: Apps (Shared)
extension Storage {
	func getUuidDirectory(for app: AppInfoPresentable) -> URL? {
		guard let uuid = app.uuid else { return nil }
		return app.isSigned
			? FileManager.default.signed(uuid)
			: FileManager.default.unsigned(uuid)
	}
	
	func getAppDirectory(for app: AppInfoPresentable) -> URL? {
		guard let url = getUuidDirectory(for: app) else { return nil }
		return FileManager.default.getPath(in: url, for: "app")
	}
	
	func deleteApp(for app: AppInfoPresentable) {
		do {
			if let url = getUuidDirectory(for: app) {
				try? FileManager.default.removeItem(at: url)
			}
			deleteSourceMetadata(for: app.uuid)
			if let object = app as? NSManagedObject {
				context.delete(object)
			}
			saveContext()
		}
	}
	
	// MARK: File eliminati dopo l'installazione
	
	private static let _strippedMarker = "sigillo.stripped"
	
	func isStripped(_ app: AppInfoPresentable) -> Bool {
		guard let url = getUuidDirectory(for: app) else { return false }
		return FileManager.default.fileExists(atPath: url.appendingPathComponent(Self._strippedMarker).path)
	}
	
	/// libera spazio ma tiene nome, icona e scadenza per Libreria e aggiornamenti
	func stripApp(_ app: AppInfoPresentable) {
		guard
			app.isSigned,
			let folder = getUuidDirectory(for: app),
			let bundle = getAppDirectory(for: app),
			let files = try? FileManager.default.contentsOfDirectory(at: bundle, includingPropertiesForKeys: nil)
		else { return }
		
		for file in files {
			let name = file.lastPathComponent
			if name == "Info.plist" || name == "embedded.mobileprovision" || file.pathExtension.lowercased() == "png" {
				continue
			}
			try? FileManager.default.removeItem(at: file)
		}
		FileManager.default.createFile(atPath: folder.appendingPathComponent(Self._strippedMarker).path, contents: nil)
	}
	
	func getCertificate(from app: AppInfoPresentable) -> CertificatePair? {
		if let signed = app as? Signed {
			return signed.certificate
		}
		return nil
	}
}

// MARK: - Helpers
struct AnyApp: Identifiable {
	let base: AppInfoPresentable
	var archive: Bool = false
	
	var id: String {
		base.uuid ?? UUID().uuidString
	}
}

protocol AppInfoPresentable {
	var name: String? { get }
	var version: String? { get }
	var identifier: String? { get }
	var date: Date? { get }
	var icon: String? { get }
	var uuid: String? { get }
	var source: URL? { get }
	var isSigned: Bool { get }
	
}

extension Signed: AppInfoPresentable {
	var isSigned: Bool { true }
}

extension Imported: AppInfoPresentable {
	var isSigned: Bool { false }
}
