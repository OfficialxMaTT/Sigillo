//
//  SigilloSettingsView.swift
//  Sigillo
//

import SwiftUI
import NimbleExtensions
import NimbleViews

struct SigilloSettingsView: View {
	@AppStorage("Feather.userTintColor") private var _tint: String = "#0066d6"
	@AppStorage("Feather.userInterfaceStyle") private var _style: Int = 0
	@AppStorage(SigilloSettingsKey.notifyUpdates) private var _notifyUpdates = true
	@AppStorage(SigilloSettingsKey.notifyExpiry) private var _notifyExpiry = true
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 0
	@AppStorage(SigilloSettingsKey.deleteAfterInstall) private var _deleteAfterInstall = false
	@State private var _isAdvanced = false
	
	private let _colors: [(name: String, hex: String)] = [
		("Blu", "#0066d6"), ("Viola", "#6b4fd8"), ("Verde", "#1c8a4a")
	]
	
	var body: some View {
		NBNavigationView("Impostazioni") {
			Form {
				Section("Aspetto") {
					HStack {
						Text("Colore principale")
						Spacer()
						ForEach(_colors, id: \.hex) { color in
							Button {
								_tint = color.hex
							} label: {
								Circle()
									.fill(Color(hex: color.hex))
									.frame(width: 30, height: 30)
									.overlay {
										if _tint.lowercased() == color.hex {
											Image(systemName: "checkmark")
												.font(.footnote.bold())
												.foregroundStyle(.white)
										}
									}
							}
							.buttonStyle(.borderless)
							.accessibilityLabel(color.name)
						}
					}
					Toggle("Tema scuro automatico", isOn: Binding(
						get: { _style == 0 },
						set: { _style = $0 ? 0 : 1 }
					))
					.tint(.green)
					if _style != 0 {
						Toggle("Tema scuro", isOn: Binding(
							get: { _style == 2 },
							set: { _style = $0 ? 2 : 1 }
						))
						.tint(.green)
					}
				}
				
				Section("Notifiche") {
					Toggle("Avvisami per gli aggiornamenti", isOn: $_notifyUpdates)
						.tint(.green)
					Toggle("Avvisami prima della scadenza", isOn: $_notifyExpiry)
						.tint(.green)
				}
				
				Section {
					Picker("Tipo server", selection: $_serverMethod) {
						Text("Tutto in locale").tag(0)
						Text("Semi Locale").tag(1)
					}
				} header: {
					Text("Installazione")
				} footer: {
					Text("Se l'installazione resta bloccata, scegli Semi Locale.")
				}
				
				Section {
					Toggle("Elimina i file dopo l'installazione", isOn: $_deleteAfterInstall)
						.tint(.green)
				} header: {
					Text("Spazio")
				} footer: {
					Text("Le app restano installate. Per rinnovarle andranno riscaricate: quelle delle repo lo fanno da sole.")
				}
				
				Section {
					Button("Impostazioni avanzate") {
						_isAdvanced = true
					}
				}
			}
			.sheet(isPresented: $_isAdvanced) {
				SettingsView()
			}
		}
		.onChange(of: _tint) { value in
			_window?.tintColor = UIColor(Color(hex: value))
		}
		.onChange(of: _style) { value in
			_window?.overrideUserInterfaceStyle = UIUserInterfaceStyle(rawValue: value) ?? .unspecified
		}
		.onChange(of: _notifyExpiry) { _ in
			Task { await SigilloNotifications.scheduleExpiry() }
		}
	}
	
	private var _window: UIWindow? {
		UIApplication.topViewController()?.view.window
	}
}
