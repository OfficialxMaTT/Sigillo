//
//  UpdateManager.swift
//  Feather
//
//  Created by Dominic on 24.05.2026.
//

import AltSourceKit
import CoreData
import Foundation
import NimbleJSON

struct AppUpdate: Identifiable, Equatable {
	let id: String
	let localUUID: String
	let localVersion: String?
	let remoteVersion: String
	let appName: String
	let bundleIdentifier: String
	let downloadURL: URL
	let sourceURL: URL
	let sourceProvenance: SourceAppProvenance
	let repository: ASRepository
	let repositoryName: String
	/// nome della variante installata, nil se non riconosciuta
	let installedName: String?
	/// tutte le varianti offerte dalla repo di origine
	let proposals: [AppUpdateProposal]
	/// vero se si può aggiornare senza far scegliere
	let isSafe: Bool
	
	static func == (lhs: AppUpdate, rhs: AppUpdate) -> Bool {
		lhs.id == rhs.id && lhs.proposals.map(\.id) == rhs.proposals.map(\.id)
	}
	
	/// la stessa proposta, pronta da scaricare
	func choosing(_ proposal: AppUpdateProposal) -> AppUpdate {
		AppUpdate(
			id: id,
			localUUID: localUUID,
			localVersion: localVersion,
			remoteVersion: proposal.version,
			appName: proposal.name,
			bundleIdentifier: bundleIdentifier,
			downloadURL: proposal.downloadURL,
			sourceURL: sourceURL,
			sourceProvenance: proposal.provenance,
			repository: repository,
			repositoryName: repositoryName,
			installedName: installedName,
			proposals: proposals,
			isSafe: isSafe
		)
	}
}

/// riconosce una variante anche quando cambiano i numeri di versione
enum SigilloVariant {
	private static let _store = "Sigillo.variantSubtitles"
	
	static func key(_ text: String?) -> String {
		(text ?? "")
			.lowercased()
			.replacingOccurrences(of: #"\bv?\d+(\.\d+)*(\s*b\d+)?\b"#, with: "", options: .regularExpression)
			.split(whereSeparator: \.isWhitespace)
			.joined(separator: " ")
	}
	
	/// ricorda le modifiche incluse nel file scaricato
	static func remember(_ subtitle: String?, for url: URL) {
		guard let subtitle else { return }
		var all = UserDefaults.standard.dictionary(forKey: _store) as? [String: String] ?? [:]
		all[url.absoluteString] = subtitle
		UserDefaults.standard.set(all, forKey: _store)
	}
	
	static func subtitle(for url: URL?) -> String? {
		guard let url else { return nil }
		return (UserDefaults.standard.dictionary(forKey: _store) as? [String: String])?[url.absoluteString]
	}
}

struct AppUpdateProposal: Identifiable {
	let id: String
	let app: ASRepository.App
	let name: String
	let subtitle: String?
	let version: String
	let downloadURL: URL
	let provenance: SourceAppProvenance
}

@MainActor
final class UpdateManager: ObservableObject {
	static let shared = UpdateManager()
	
	typealias RepositoryDataHandler = Result<ASRepository, Error>
	
	@Published private(set) var updates: [String: AppUpdate] = [:]
	@Published private(set) var isChecking = false
	@Published private(set) var lastCheckedDate: Date?
	
	private let _dataService = NBFetchService()
	
	private init() {}
	
	func update(for app: AppInfoPresentable) -> AppUpdate? {
		guard let uuid = app.uuid else { return nil }
		return updates[uuid]
	}
	
	func checkForUpdates(
		sources: [AltSource],
		localApps: [AppInfoPresentable]
	) async {
		guard !isChecking else { return }
		
		isChecking = true
		defer {
			isChecking = false
			lastCheckedDate = Date()
		}
		
		let repositories = await _fetchRepositories(from: sources)
		updates = _findUpdates(repositories: repositories, localApps: localApps)
	}
	
	private func _fetchRepositories(from sources: [AltSource]) async -> [(AltSource, ASRepository)] {
		var repositories: [(AltSource, ASRepository)] = []
		
		for source in sources {
			guard let url = source.sourceURL else {
				continue
			}
			
			guard let repository = await _fetchRepository(from: url) else {
				continue
			}
			
			repositories.append((source, repository))
		}
		
		return repositories
	}
	
	private func _fetchRepository(from url: URL) async -> ASRepository? {
		await withCheckedContinuation { continuation in
			_dataService.fetch(from: url) { (result: RepositoryDataHandler) in
				switch result {
				case .success(let repository):
					continuation.resume(returning: repository)
				case .failure:
					continuation.resume(returning: nil)
				}
			}
		}
	}
	
	private func _findUpdates(
		repositories: [(AltSource, ASRepository)],
		localApps: [AppInfoPresentable]
	) -> [String: AppUpdate] {
		var foundUpdates: [String: AppUpdate] = [:]
		let metadataByUUID = Storage.shared.getSourceMetadata().reduce(into: [String: AppSourceMetadata]()) {
			$0[$1.appUUID] = $1
		}
		let metadataCandidates = localApps.compactMap { app -> SourceMetadataCandidate? in
			guard
				let uuid = app.uuid,
				let metadata = metadataByUUID[uuid]
			else {
				return nil
			}
			return SourceMetadataCandidate(appUUID: uuid, app: app, metadata: metadata)
		}
		
		for localApp in localApps {
			guard let localUUID = localApp.uuid else {
				continue
			}
			
			let sourceAppIdentifier: String
			let sourceAppVersion: String?
			let storedSourceURL: URL
			let storedName: String?
			let storedDownloadURL: URL?
			if let directMetadata = metadataByUUID[localUUID] {
				guard
					let metadataSourceAppIdentifier = directMetadata.sourceAppIdentifier,
					let metadataSourceURL = directMetadata.sourceRepositoryURL
				else {
					continue
				}
				
				sourceAppIdentifier = metadataSourceAppIdentifier
				sourceAppVersion = directMetadata.sourceAppVersion
				storedSourceURL = metadataSourceURL
				storedName = directMetadata.sourceAppName
				storedDownloadURL = directMetadata.sourceAppDownloadURL
			} else if let fallback = _fallbackMetadataCandidate(
				for: localApp,
				localUUID: localUUID,
				candidates: metadataCandidates
			) {
				guard
					let metadataSourceAppIdentifier = fallback.metadata.sourceAppIdentifier,
					let metadataSourceURL = fallback.metadata.sourceRepositoryURL
				else {
					continue
				}
				
				sourceAppIdentifier = metadataSourceAppIdentifier
				sourceAppVersion = fallback.metadata.sourceAppVersion
				storedSourceURL = metadataSourceURL
				storedName = fallback.metadata.sourceAppName
				storedDownloadURL = fallback.metadata.sourceAppDownloadURL
				Storage.shared.copySourceMetadata(
					from: fallback.appUUID,
					to: localUUID,
					kind: localApp.isSigned ? .signed : .imported
				)
			} else if
				let localSourceURL = localApp.source,
				let localIdentifier = localApp.identifier
			{
				sourceAppIdentifier = localIdentifier
				sourceAppVersion = localApp.version
				storedSourceURL = localSourceURL
				storedName = localApp.name
				storedDownloadURL = nil
			} else {
				continue
			}
			
			for (source, repository) in repositories {
				guard let sourceURL = source.sourceURL else {
					continue
				}
				
				guard _matchesStoredRepository(storedSourceURL: storedSourceURL, sourceURL: sourceURL) else {
					continue
				}
				
				guard let update = _update(
					localUUID: localUUID,
					appIdentifier: sourceAppIdentifier,
					installedVersion: sourceAppVersion ?? localApp.version,
					installedName: storedName,
					installedDownloadURL: storedDownloadURL,
					sourceURL: sourceURL,
					repository: repository
				) else {
					continue
				}
				
				foundUpdates[localUUID] = update
				break
			}
		}
		
		return foundUpdates
	}
	
	/// cerca le novità solo tra le voci della repo di origine
	private func _update(
		localUUID: String,
		appIdentifier: String,
		installedVersion: String?,
		installedName: String?,
		installedDownloadURL: URL?,
		sourceURL: URL,
		repository: ASRepository
	) -> AppUpdate? {
		// la stessa app può comparire più volte, in varianti diverse
		let entries = repository.apps.filter { $0.id == appIdentifier }
		let mine = _installedVariant(
			entries,
			name: installedName,
			downloadURL: installedDownloadURL
		)
		
		func isNewer(_ app: ASRepository.App) -> Bool {
			guard let version = app.currentVersion, !version.isEmpty, app.currentDownloadUrl != nil else {
				return false
			}
			guard let installedVersion else { return true }
			return version.compare(installedVersion, options: .numeric) == .orderedDescending
		}
		
		// variante non riconosciuta: si segnala qualsiasi versione più nuova
		let newer = (mine.isEmpty ? entries : mine).filter(isNewer)
		guard !newer.isEmpty else { return nil }
		
		func proposal(_ app: ASRepository.App) -> AppUpdateProposal? {
			guard
				let version = app.currentVersion, !version.isEmpty,
				let downloadURL = app.currentDownloadUrl,
				// è il file già installato
				!(version == installedVersion && downloadURL == installedDownloadURL),
				let provenance = SourceAppProvenance(sourceURL: sourceURL, repository: repository, app: app)
			else {
				return nil
			}
			return AppUpdateProposal(
				id: "\(app.currentName)|\(app.subtitle ?? "")|\(version)|\(downloadURL.absoluteString)",
				app: app,
				name: app.currentName,
				subtitle: app.subtitle,
				version: version,
				downloadURL: downloadURL,
				provenance: provenance
			)
		}
		
		func order(_ lhs: AppUpdateProposal, _ rhs: AppUpdateProposal) -> Bool {
			lhs.version.compare(rhs.version, options: .numeric) == .orderedDescending
		}
		
		// prima la propria variante, poi le altre
		let mineProposals = newer.compactMap(proposal).sorted(by: order)
		let others = entries
			.filter { entry in
				!newer.contains { $0.uuid == entry.uuid }
				&& !mine.contains { $0.uuid == entry.uuid }
			}
			.compactMap(proposal)
			.sorted(by: order)
		// una sola voce per variante, la più recente
		var seen = Set<String>()
		let proposals = (mineProposals + others).filter {
			seen.insert(SigilloVariant.key($0.name) + "|" + SigilloVariant.key($0.subtitle)).inserted
		}
		guard let best = proposals.first else { return nil }
		
		return AppUpdate(
			id: localUUID,
			localUUID: localUUID,
			localVersion: installedVersion,
			remoteVersion: best.version,
			appName: best.name,
			bundleIdentifier: appIdentifier,
			downloadURL: best.downloadURL,
			sourceURL: sourceURL,
			sourceProvenance: best.provenance,
			repository: repository,
			repositoryName: repository.name ?? sourceURL.host ?? sourceURL.absoluteString,
			installedName: mine.isEmpty ? nil : installedName,
			proposals: proposals,
			isSafe: !mine.isEmpty
		)
	}
	
	/// le voci che corrispondono alla variante installata; vuoto se non è chiaro
	private func _installedVariant(
		_ entries: [ASRepository.App],
		name: String?,
		downloadURL: URL?
	) -> [ASRepository.App] {
		// se nella repo c'è una sola voce, è quella anche se ha cambiato nome
		if entries.count == 1 { return entries }
		
		let sameName = entries.filter { SigilloVariant.key($0.currentName) == SigilloVariant.key(name) }
		if Set(sameName.map { SigilloVariant.key($0.subtitle) }).count <= 1 { return sameName }
		
		// stesso nome con modifiche diverse: servono quelle scelte a suo tempo
		let subtitle = SigilloVariant.subtitle(for: downloadURL)
			?? entries.first { $0.currentDownloadUrl == downloadURL }?.subtitle
		guard let subtitle else { return [] }
		return sameName.filter { SigilloVariant.key($0.subtitle) == SigilloVariant.key(subtitle) }
	}
	
	private func _matchesStoredRepository(
		storedSourceURL: URL,
		sourceURL: URL
	) -> Bool {
		_normalizedSourceURL(storedSourceURL) == _normalizedSourceURL(sourceURL)
	}
	
	private func _normalizedSourceURL(_ url: URL) -> String {
		var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
		let scheme = components?.scheme?.lowercased()
		let host = components?.host?.lowercased()
		components?.scheme = scheme
		components?.host = host
		components?.fragment = nil
		
		let normalized = components?.url ?? url
		let absoluteString = normalized.absoluteString
		return absoluteString.hasSuffix("/") ? String(absoluteString.dropLast()) : absoluteString
	}
	
	private func _fallbackMetadataCandidate(
		for localApp: AppInfoPresentable,
		localUUID: String,
		candidates: [SourceMetadataCandidate]
	) -> SourceMetadataCandidate? {
		guard
			localApp.isSigned,
			let localIdentifier = localApp.identifier,
			let localVersion = localApp.version
		else {
			return nil
		}
		
		return candidates.first {
			$0.appUUID != localUUID &&
			!$0.app.isSigned &&
			$0.app.identifier == localIdentifier &&
			$0.app.version == localVersion
		}
	}
}

private struct SourceMetadataCandidate {
	let appUUID: String
	let app: AppInfoPresentable
	let metadata: AppSourceMetadata
}
