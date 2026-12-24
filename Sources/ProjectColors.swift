import SwiftUI

/// A color the user gives a project, to tell its rows apart. The name always stays next to it.
enum ProjectColor: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, teal, blue, purple, pink
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var color: Color {
        switch self {
        case .red: Color(red:0.95,green:0.41,blue:0.41)
        case .orange: Color(red:0.98,green:0.59,blue:0.29)
        case .yellow: Color(red:0.96,green:0.85,blue:0.36)
        case .green: Color(red:0.45,green:0.79,blue:0.41)
        case .teal: Color(red:0.27,green:0.75,blue:0.79)
        case .blue: Color(red:0.37,green:0.61,blue:1)
        case .purple: Color(red:0.67,green:0.51,blue:0.98)
        case .pink: Color(red:0.97,green:0.52,blue:0.76)
        }
    }
    /// Menus only draw images, so each color is one.
    static let swatches: [Self:NSImage] = Dictionary(uniqueKeysWithValues:allCases.map { one in
        (one,NSImage(size:NSSize(width:12,height:12),flipped:false) { place in
            NSColor(one.color).setFill()
            NSBezierPath(ovalIn:place.insetBy(dx:1,dy:1)).fill()
            return true
        })
    })
}

extension Store {
    /// Separate copies have the color of their project.
    func projectColor(_ folder: String) -> ProjectColor? { local.projectColors?[settingsFolder(folder)].flatMap(ProjectColor.init) }
    func setProjectColor(_ color: ProjectColor?,for folder: String) {
        guard !folder.isEmpty else {return}
        var all = local.projectColors ?? [:]
        all[settingsFolder(folder)] = color?.rawValue
        local.projectColors = all.isEmpty ? nil:all
        local.save()
    }
}

struct ColorBar: View {
    let color: ProjectColor?
    var body: some View {
        if let color {Capsule().fill(color.color).frame(width:3).accessibilityElement().accessibilityLabel(color.title+" project")}
    }
}

struct ProjectColorMenu: View {
    let store: Store
    let folder: String
    var body: some View {
        if !folder.isEmpty {
            let chosen = store.projectColor(folder)
            Menu("Project color") {
                Button((chosen == nil ? "✓ ":"")+"None") {store.setProjectColor(nil,for:folder)}
                Divider()
                ForEach(ProjectColor.allCases) { one in
                    Button {store.setProjectColor(one,for:folder)} label:{
                        Label {Text((chosen == one ? "✓ ":"")+one.title)} icon:{if let image = ProjectColor.swatches[one] {Image(nsImage:image)}}
                    }
                }
            }
        }
    }
}
