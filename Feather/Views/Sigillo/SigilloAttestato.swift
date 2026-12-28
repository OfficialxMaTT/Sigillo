//
//  SigilloAttestato.swift
//  Sigillo
//
//  Il certificato disegnato come un attestato, con sigillo e timbro.
//

import SwiftUI
import NimbleExtensions

// MARK: - Attestato
struct SigilloAttestato: View {
	let name: String
	/// "Valido", "Scaduto" o "Revocato"
	let state: String
	let expiry: String
	let rows: [(String, String)]
	
	private var _isValid: Bool { state == "Valido" }
	private var _ink: Color { Color(hex: _isValid ? "#8a6a1f" : "#77777f") }
	private var _paper: Color { Color(hex: _isValid ? "#fbf6e9" : "#f1f0ec") }
	private var _text: Color { Color(hex: "#241f14") }
	private var _soft: Color { Color(hex: "#5c5340") }
	
	var body: some View {
		VStack(spacing: 0) {
			Text("SIGILLO")
				.font(.system(.caption2, design: .serif).bold())
				.tracking(3)
				.foregroundStyle(_ink)
			Text("Attestato di firma")
				.font(.system(.title, design: .serif).italic())
				.padding(.top, 6)
			Rectangle()
				.fill(_ink)
				.frame(width: 70, height: 1)
				.padding(.vertical, 10)
			Text("Si attesta che il certificato")
				.font(.system(.caption, design: .serif))
				.foregroundStyle(_soft)
			Text(name)
				.font(.system(.title3, design: .serif).bold())
				.padding(.vertical, 6)
			Text(_isValid ? "può firmare le tue app" : "non può più firmare le tue app")
				.font(.system(.caption, design: .serif))
				.foregroundStyle(_soft)
			
			VStack(spacing: 0) {
				ForEach(rows, id: \.0) { row in
					HStack(alignment: .firstTextBaseline) {
						Text(row.0).foregroundStyle(_soft)
						Spacer()
						Text(row.1).bold().multilineTextAlignment(.trailing)
					}
					.font(.system(.footnote, design: .serif))
					.padding(.vertical, 7)
					SigilloDottedLine()
						.stroke(_ink, style: StrokeStyle(lineWidth: 1, dash: [1, 3]))
						.frame(height: 1)
				}
			}
			.padding(.top, 12)
			
			Text(expiry)
				.font(.system(.caption, design: .serif))
				.foregroundStyle(_soft)
				.padding(.top, 10)
			
			HStack {
				_stamp()
				Spacer()
				SigilloSeal(isValid: _isValid)
			}
			.padding(.top, 6)
		}
		.multilineTextAlignment(.center)
		.foregroundStyle(_text)
		.padding(.horizontal, 24)
		.padding(.top, 26)
		.padding(.bottom, 14)
		.frame(maxWidth: .infinity)
		.overlay(Rectangle().strokeBorder(_ink, lineWidth: 2))
		.overlay(Rectangle().strokeBorder(_ink, lineWidth: 1).padding(7))
		.padding(10)
		.background(_paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
		.shadow(color: .black.opacity(0.15), radius: 14, y: 8)
		.accessibilityElement(children: .combine)
	}
	
	private func _stamp() -> some View {
		let color = Color(hex: _isValid ? "#1c7a3f" : "#b3121f")
		return Text(state.uppercased())
			.font(.system(.title3, design: .serif).bold())
			.tracking(2)
			.foregroundStyle(color)
			.padding(.horizontal, 14)
			.padding(.vertical, 8)
			.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color, lineWidth: 2.5))
			.padding(3)
			.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color, lineWidth: 1))
			.rotationEffect(.degrees(-12))
	}
}

// MARK: - Sigillo di ceralacca
struct SigilloSeal: View {
	let isValid: Bool
	
	private var _dark: Color { Color(hex: isValid ? "#8f1d2c" : "#77777f") }
	private var _light: Color { Color(hex: isValid ? "#b3263a" : "#9a9aa2") }
	
	var body: some View {
		ZStack(alignment: .top) {
			// nastri
			HStack(spacing: 14) {
				SigilloRibbon().fill(_dark).frame(width: 22, height: 54).rotationEffect(.degrees(18))
				SigilloRibbon().fill(_dark).frame(width: 22, height: 54).rotationEffect(.degrees(-18))
			}
			.padding(.top, 76)
			
			ZStack {
				SigilloScallop().fill(_light)
				Circle().stroke(Color.white.opacity(0.55), lineWidth: 1.5).padding(12)
				Circle().fill(_dark).padding(18)
				Image(systemName: "wand.and.stars")
					.font(.system(size: 32, weight: .semibold))
					.foregroundStyle(.white)
			}
			.frame(width: 104, height: 104)
		}
		.frame(width: 110, height: 134, alignment: .top)
		.accessibilityHidden(true)
	}
}

// MARK: - Shapes
struct SigilloScallop: Shape {
	func path(in rect: CGRect) -> Path {
		let center = CGPoint(x: rect.midX, y: rect.midY)
		let radius = min(rect.width, rect.height) / 2
		var path = Path()
		for index in 0..<48 {
			let angle = Double(index) * .pi / 24
			let length = index % 2 == 0 ? radius : radius - 5
			let point = CGPoint(
				x: center.x + length * CGFloat(cos(angle)),
				y: center.y + length * CGFloat(sin(angle))
			)
			if index == 0 {
				path.move(to: point)
			} else {
				path.addLine(to: point)
			}
		}
		path.closeSubpath()
		return path
	}
}

struct SigilloRibbon: Shape {
	func path(in rect: CGRect) -> Path {
		var path = Path()
		path.move(to: CGPoint(x: rect.minX, y: rect.minY))
		path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
		path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
		path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 9))
		path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
		path.closeSubpath()
		return path
	}
}

struct SigilloDottedLine: Shape {
	func path(in rect: CGRect) -> Path {
		var path = Path()
		path.move(to: CGPoint(x: rect.minX, y: rect.midY))
		path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
		return path
	}
}
