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
					_bigCard(cert)
					_details(cert)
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
					Text("Aggiungi certificato")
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
	
	private func _bigCard(_ cert: CertificatePair) -> some View {
		VStack(alignment: .leading, spacing: 22) {
			HStack {
				Text("IN USO")
				Spacer()
				Text(_state(cert))
					.padding(.horizontal, 12)
					.padding(.vertical, 5)
					.background(Color.white.opacity(0.18), in: Capsule())
			}
			.font(.footnote.bold())
			VStack(alignment: .leading, spacing: 4) {
				Text(_name(cert)).font(.title2.bold())
				Text("Scade il \(_date(cert))").font(.subheadline)
			}
			HStack(spacing: 8) {
				ForEach([".p12", ".mobileprovision"], id: \.self) { item in
					Text(item)
						.font(.footnote.weight(.semibold))
						.padding(.horizontal, 10)
						.padding(.vertical, 6)
						.background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
				}
			}
		}
		.foregroundStyle(.white)
		.padding(22)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(
			LinearGradient(
				colors: [Color.accentColor, Color.accentColor.opacity(0.65)],
				startPoint: .topLeading,
				endPoint: .bottomTrailing
			),
			in: RoundedRectangle(cornerRadius: 26, style: .continuous)
		)
		.background(Color.black, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
		.onTapGesture { _info = cert }
		.contextMenu { _actions(cert) }
	}
	
	@ViewBuilder
	private func _details(_ cert: CertificatePair) -> some View {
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
			VStack(spacing: 0) {
				SigilloInfoLine(title: "Dispositivi nel profilo", value: devices)
				SigilloInfoLine(title: "Tipo di profilo", value: type)
				SigilloInfoLine(title: "Vale per", value: appID?.hasSuffix("*") == true ? "Tutte le app" : "Un solo identificativo")
				SigilloInfoLine(title: "Team", value: data.TeamName, divider: false)
			}
			.sigilloCard()
		}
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
