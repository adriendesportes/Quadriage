import AppKit
import QuadriageCore
import SwiftUI

struct QuadrillagesView: View {
    @EnvironmentObject private var model: AppModel
    @LocalState private var selection: UUID? = nil

    private var index: Int? { model.quadrillages.firstIndex { $0.id == selection } }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 250)
            Divider()
            Group {
                if let index {
                    QuadrillageEditor(quadrillage: Binding(
                        get: { index < model.quadrillages.count ? model.quadrillages[index] : .halves },
                        set: { if index < model.quadrillages.count { model.quadrillages[index] = $0 } }
                    ))
                    .id(selection)
                } else {
                    ContentUnavailableView("Aucun quadrillage choisi", systemImage: "rectangle.split.2x2",
                                           description: Text("Choisissez un quadrillage dans la liste ou ajoutez-en un."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { if index == nil { selection = model.quadrillages.first?.id } }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach($model.quadrillages) { $q in
                    HStack(spacing: 10) {
                        Toggle("Afficher \(q.name) au glisser", isOn: $q.isEnabled).labelsHidden().toggleStyle(.checkbox)
                            .help("Afficher ce quadrillage quand je déplace une fenêtre")
                        QuadrillageThumbnail(quadrillage: q).frame(width: 44, height: 28)
                        Text(q.name).lineLimit(1).foregroundStyle(q.isEnabled ? .primary : .secondary)
                    }
                    .padding(.vertical, 4)
                    .tag(q.id)
                }
                .onMove { model.quadrillages.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.sidebar)
            .onDeleteCommand(perform: remove)
            Divider()
            HStack(spacing: 14) {
                Menu {
                    Button("Quadrillage vierge") { add(Quadrillage(name: "Nouveau quadrillage", columnCount: 3, rowCount: 2)) }
                    Section("Modèles") {
                        ForEach(Quadrillage.templates) { t in Button(t.name) { add(t) } }
                    }
                } label: {
                    Label("Ajouter", systemImage: "plus")
                }
                .menuStyle(.borderlessButton).fixedSize()
                Spacer()
                Button("Dupliquer", systemImage: "plus.square.on.square", action: duplicate).help("Dupliquer").disabled(index == nil)
                Button("Supprimer", systemImage: "trash", action: remove).help("Supprimer").disabled(index == nil)
            }
            .labelStyle(.titleAndIcon)
            .buttonStyle(IconButtonStyle())
            .padding(.horizontal, 12).padding(.vertical, 9)
        }
    }

    private func add(_ q: Quadrillage) {
        var new = q
        new.id = UUID()
        let names = Set(model.quadrillages.map(\.name))
        var n = 2
        while names.contains(new.name) {
            new.name = "\(q.name) \(n)"
            n += 1
        }
        model.quadrillages.append(new)
        selection = new.id
    }

    private func duplicate() {
        if let index { add(model.quadrillages[index]) }
    }

    private func remove() {
        guard let index else { return }
        model.quadrillages.remove(at: index)
        selection = model.quadrillages.isEmpty ? nil : model.quadrillages[min(index, model.quadrillages.count - 1)].id
    }
}

private struct IconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).contentShape(Rectangle())
            .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.6 : 1)
    }
}

struct QuadrillageThumbnail: View {
    let quadrillage: Quadrillage

    var body: some View {
        Canvas { context, size in
            for zone in quadrillage.zones {
                let n = quadrillage.normalizedRect(of: zone)
                let r = CGRect(x: n.minX * size.width, y: n.minY * size.height, width: n.width * size.width, height: n.height * size.height)
                    .insetBy(dx: 1, dy: 1)
                context.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(.primary.opacity(quadrillage.isEnabled ? 0.35 : 0.15)))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Éditeur

private struct QuadrillageEditor: View {
    @Binding var quadrillage: Quadrillage

    private var aspect: CGFloat {
        guard let area = NSScreen.main?.visibleFrame, area.height > 0 else { return 1.6 }
        return min(max(area.width / area.height, 0.6), 2.4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Nom", text: $quadrillage.name).font(.title3).textFieldStyle(.roundedBorder)
            HStack(spacing: 24) {
                Stepper("Colonnes : \(quadrillage.columns.count)",
                        value: Binding(get: { quadrillage.columns.count }, set: { quadrillage.setColumnCount($0) }),
                        in: 1...Quadrillage.maximumDivisions)
                Stepper("Lignes : \(quadrillage.rows.count)",
                        value: Binding(get: { quadrillage.rows.count }, set: { quadrillage.setRowCount($0) }),
                        in: 1...Quadrillage.maximumDivisions)
                Spacer()
                Button("Égaliser") { quadrillage.equalize() }.help("Donner la même taille à toutes les colonnes et à toutes les lignes")
            }
            .monospacedDigit()
            GridCanvas(quadrillage: $quadrillage)
                .aspectRatio(aspect, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("Tirez une séparation pour changer les proportions. Glissez sur plusieurs cases pour les fusionner, cliquez sur une zone fusionnée pour la diviser.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
    }
}

private struct GridCanvas: View {
    @Binding var quadrillage: Quadrillage
    @LocalState private var gesture: Mode? = nil
    @LocalState private var hovered: CellSpan? = nil

    private enum Mode: Equatable {
        case column(Int), row(Int)
        case select(from: CellSpan, to: CellSpan)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5))
                ForEach(quadrillage.zones, id: \.self) { zone in
                    let n = quadrillage.normalizedRect(of: zone)
                    let active = isSelected(zone)
                    RoundedRectangle(cornerRadius: 7)
                        .fill(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(zone == hovered && gesture == nil ? 0.16 : 0.09)))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.2)))
                        .overlay {
                            Text("\(percent(n.width)) × \(percent(n.height))")
                                .font(.callout).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                                .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary)).padding(4)
                        }
                        .padding(3)
                        .frame(width: n.width * size.width, height: n.height * size.height)
                        .offset(x: n.minX * size.width, y: n.minY * size.height)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Zone, \(percent(n.width)) de large, \(percent(n.height)) de haut")
                        .accessibilityAction(named: "Diviser") { quadrillage.split(zone) }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard case let .active(p) = phase else {
                    hovered = nil
                    return NSCursor.arrow.set()
                }
                hovered = quadrillage.zone(at: normalized(p, size))
                switch divider(at: p, size) {
                case .column: NSCursor.resizeLeftRight.set()
                case .row: NSCursor.resizeUpDown.set()
                default: NSCursor.arrow.set()
                }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let mode = gesture ?? divider(at: value.startLocation, size)
                        ?? quadrillage.zone(at: normalized(value.startLocation, size)).map { .select(from: $0, to: $0) }
                    let p = normalized(value.location, size)
                    switch mode {
                    case let .column(i): quadrillage.moveColumnDivider(i, to: p.x)
                    case let .row(i): quadrillage.moveRowDivider(i, to: p.y)
                    case let .select(from, _):
                        gesture = quadrillage.zone(at: p).map { .select(from: from, to: $0) } ?? mode
                        return
                    case nil: return
                    }
                    gesture = mode
                }
                .onEnded { _ in
                    if case let .select(from, to) = gesture {
                        if from == to { quadrillage.split(from) } else { quadrillage.merge(from, to) }
                    }
                    gesture = nil
                })
        }
    }

    private func percent(_ v: CGFloat) -> String { "\(Int((v * 100).rounded())) %" }

    private func normalized(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: p.x / max(size.width, 1), y: p.y / max(size.height, 1))
    }

    private func isSelected(_ zone: CellSpan) -> Bool {
        guard case let .select(from, to) = gesture, from != to || from.isMerged else { return false }
        return quadrillage.boundingSpan(from, to).intersects(zone)
    }

    /// Séparation sous le pointeur, sauf là où une zone fusionnée la recouvre.
    private func divider(at p: CGPoint, _ size: CGSize) -> Mode? {
        let n = normalized(p, size), reach: CGFloat = 7
        for (i, edge) in quadrillage.columnEdges.dropFirst().dropLast().enumerated() where abs(edge * size.width - p.x) < reach {
            let e = 0.5 / size.width
            if quadrillage.zone(at: CGPoint(x: edge - e, y: n.y)) != quadrillage.zone(at: CGPoint(x: edge + e, y: n.y)) { return .column(i) }
        }
        for (i, edge) in quadrillage.rowEdges.dropFirst().dropLast().enumerated() where abs(edge * size.height - p.y) < reach {
            let e = 0.5 / size.height
            if quadrillage.zone(at: CGPoint(x: n.x, y: edge - e)) != quadrillage.zone(at: CGPoint(x: n.x, y: edge + e)) { return .row(i) }
        }
        return nil
    }
}
