//
//  SigilloCertificatesView.swift
//  Sigillo
//

import SwiftUI
import NimbleExtensions
import CoreData
import NimbleViews

struct SigilloCertificatesView: View {
	@AppStorage("feather.selectedCert") private var _selected: Int = 0
	@State private var _isAdding = false
	@State private var _info: CertificatePair?
	@State private var _toDelete: CertificatePair?
	@State private var _isDeleting = false
	
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>
	
	private var _current: CertificatePair? {
		_certificates.indices.contains(_selected) ? _certificates[_selected] : _certificates.first
	}
	
	var body: some View {
		NBNavigationView("Certificati") {
			SigilloScreen(title: "Certificati") {
				if let cert = _current {
					_attestato(cert)
				} else {
					Text("Aggiungi il tuo certificato (.p12 e .mobileprovision) per firmare le app.")
						.foregroundStyle(.secondary)
						.sigilloCard()
				}
				
				if _certificates.count > 1 {
					_list()
				}
				
				Button {
					_isAdding = true
				} label: {
					Text(_current.map { _state($0) != "Valido" } == true ? "Sostituisci certificato" : "Aggiungi certificato")
						.font(.headline)
						.frame(maxWidth: .infinity, minHeight: 52)
						.background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
				}
			}
			.sheet(item: $_info) { cert in
				CertificatesInfoView(cert: cert)
			}
			.sheet(isPresented: $_isAdding) {
				CertificatesAddView()
					.presentationDetents([.medium])
			}
			.confirmationDialog("Eliminare il certificato?", isPresented: $_isDeleting, titleVisibility: .visible) {
				Button("Elimina", role: .destructive) {
					if let cert = _toDelete {
						_selected = 0
						Storage.shared.deleteCertificate(for: cert)
					}
				}
				Button("Annulla", role: .cancel) {}
			}
		}
	}
	
	private func _name(_ cert: CertificatePair) -> String {
		cert.nickname ?? Storage.shared.getProvisionFileDecoded(for: cert)?.Name ?? "Certificato"
	}
	
	private func _state(_ cert: CertificatePair) -> String {
		if cert.revoked { return "Revocato" }
		if (cert.expiration ?? .distantPast) < Date() { return "Scaduto" }
		return "Valido"
	}
	
	private func _date(_ cert: CertificatePair) -> String {
		guard let date = cert.expiration else { return "–" }
		return DateFormatter.localizedString(from: date, dateStyle: .long, timeStyle: .none)
	}
	
	private func _attestato(_ cert: CertificatePair) -> some View {
		var rows: [(String, String)] = []
		if let data = Storage.shared.getProvisionFileDecoded(for: cert) {
			let devices: String = {
				if data.ProvisionsAllDevices == true { return "Tutti" }
				if let list = data.ProvisionedDevices { return "\(list.count)" }
				return "–"
			}()
			let type: String = {
				if data.ProvisionsAllDevices == true { return "Enterprise" }
				if data.Entitlements?["get-task-allow"]?.value as? Bool == true { return "Sviluppo" }
				if data.ProvisionedDevices != nil { return "Ad Hoc" }
				return "Distribuzione"
			}()
			let appID = data.Entitlements?["application-identifier"]?.value as? String
			rows = [
				("Tipo di profilo", type),
				("Dispositivi nel profilo", devices),
				("Vale per", appID?.hasSuffix("*") == true ? "Tutte le app" : "Un solo identificativo"),
				("Team", data.TeamName)
			]
		}
		
		return SigilloAttestato(name: _name(cert), state: _state(cert), expiry: _expiry(cert), rows: rows)
			.onTapGesture { _info = cert }
			.contextMenu { _actions(cert) }
	}
	
	private func _expiry(_ cert: CertificatePair) -> String {
		guard let date = cert.expiration else { return "Scadenza non disponibile" }
		if date < Date() { return "Scaduto il \(_date(cert))" }
		let days = Int(date.timeIntervalSinceNow / 86400)
		let left = days == 0 ? "oggi" : (days == 1 ? "tra 1 giorno" : "tra \(days) giorni")
		return "Scade il \(_date(cert)) · \(left)"
	}
	
	private func _list() -> some View {
		VStack(alignment: .leading, spacing: 4) {
			Text("I tuoi certificati").font(.title3.bold())
			ForEach(Array(_certificates.enumerated()), id: \.element.objectID) { index, cert in
				Button {
					_selected = index
				} label: {
					HStack {
						Text(_name(cert)).foregroundStyle(Color.primary)
						Spacer()
						if cert.objectID == _current?.objectID {
							Image(systemName: "checkmark")
						}
					}
					.frame(minHeight: 44)
				}
				.contextMenu { _actions(cert) }
			}
		}
		.sigilloCard()
	}
	
	@ViewBuilder
	private func _actions(_ cert: CertificatePair) -> some View {
		Button("Dettagli", systemImage: "info.circle") { _info = cert }
		Button("Controlla se è revocato", systemImage: "person.text.rectangle") {
			Storage.shared.revokagedCertificate(for: cert)
		}
		if cert.isDefault != true {
			Button("Elimina", systemImage: "trash", role: .destructive) {
				_toDelete = cert
				_isDeleting = true
			}
		}
	}
}
