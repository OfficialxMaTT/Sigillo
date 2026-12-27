//
//  SigilloUI.swift
//  Sigillo
//

import SwiftUI
import NimbleExtensions
import NimbleViews
import AltSourceKit

// MARK: - Screen
struct SigilloScreen<Content: View>: View {
	let title: String
	@ViewBuilder var content: () -> Content
	
	var body: some View {
		ScrollView {
			LazyVStack(alignment: .leading, spacing: 16) {
				content()
			}
			.padding(.horizontal, 20)
			.padding(.bottom, 24)
		}
		.background(Color(uiColor: .systemGroupedBackground))
		.navigationTitle(title)
		.navigationBarTitleDisplayMode(.large)
	}
}

// MARK: - Card
extension View {
	func sigilloCard(radius: CGFloat = 22) -> some View {
		self
			.padding(16)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(
				Color(uiColor: .secondarySystemGroupedBackground),
				in: RoundedRectangle(cornerRadius: radius, style: .continuous)
			)
	}
}

// MARK: - Buttons
struct SigilloPill: View {
	let title: String
	var prominent = false
	
	var body: some View {
		Text(title)
			.font(.subheadline.bold())
			.lineLimit(1)
			.foregroundStyle(prominent ? Color.white : Color.accentColor)
			.padding(.horizontal, 18)
			.frame(height: prominent ? 44 : 34)
			.background(
				Capsule().fill(prominent ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
			)
	}
}

// MARK: - Info line
struct SigilloInfoLine: View {
	let title: String
	let value: String
	var divider = true
	
	var body: some View {
		VStack(spacing: 0) {
			HStack(alignment: .firstTextBaseline, spacing: 10) {
				Text(title)
					.foregroundStyle(.secondary)
				Spacer()
				Text(value)
					.multilineTextAlignment(.trailing)
			}
			.font(.subheadline)
			.padding(.vertical, 13)
			if divider {
				Divider()
			}
		}
	}
}

// MARK: - App list card
struct SigilloAppList: View {
	let title: String
	let apps: [ASRepository.App]
	let sourceURL: URL?
	let repository: ASRepository
	
	var body: some View {
		LazyVStack(alignment: .leading, spacing: 10) {
			Text(title)
				.font(.title3.bold())
			ForEach(apps, id: \.uuid) { app in
				HStack(spacing: 8) {
					NavigationLink {
						SourceAppsDetailView(sourceURL: sourceURL, source: repository, app: app)
					} label: {
						FRIconCellView(
							title: app.currentName,
							subtitle: SourceAppsCellView.appDescription(app: app),
							iconUrl: app.iconURL
						)
					}
					.buttonStyle(.plain)
					SigilloGetButton(app: app, repository: repository, sourceURL: sourceURL)
				}
				if app.uuid != apps.last?.uuid {
					Divider()
				}
			}
		}
		.sigilloCard()
	}
}
