import ShioriCore
import SwiftUI

/// Dynamic SwiftUI filter form rendered directly from an extension's `getFilterList()` definitions.
struct DynamicFilterSheet: View {
    let definitions: [FilterDefinition]
    let onApply: ([FilterValue]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var textValues: [String: String] = [:]
    @State private var checkboxValues: [String: Bool] = [:]
    @State private var triStateValues: [String: TriStateValue] = [:]
    @State private var selectValues: [String: Int] = [:]
    @State private var sortValues: [String: (index: Int, ascending: Bool)] = [:]

    init(
        definitions: [FilterDefinition],
        initialValues: [FilterValue],
        onApply: @escaping ([FilterValue]) -> Void
    ) {
        self.definitions = definitions
        self.onApply = onApply

        var initialText: [String: String] = [:]
        var initialCheckbox: [String: Bool] = [:]
        var initialTri: [String: TriStateValue] = [:]
        var initialSelect: [String: Int] = [:]
        var initialSort: [String: (index: Int, ascending: Bool)] = [:]

        Self.seedDefaults(
            from: definitions,
            text: &initialText,
            checkbox: &initialCheckbox,
            tri: &initialTri,
            select: &initialSelect,
            sort: &initialSort
        )

        for value in initialValues {
            switch value {
            case .text(let key, let val): initialText[key] = val
            case .checkbox(let key, let val): initialCheckbox[key] = val
            case .triState(let key, let val): initialTri[key] = val
            case .select(let key, let idx): initialSelect[key] = idx
            case .sort(let key, let idx, let asc): initialSort[key] = (idx, asc)
            }
        }

        _textValues = State(initialValue: initialText)
        _checkboxValues = State(initialValue: initialCheckbox)
        _triStateValues = State(initialValue: initialTri)
        _selectValues = State(initialValue: initialSelect)
        _sortValues = State(initialValue: initialSort)
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(Array(definitions.enumerated()), id: \.offset) { _, definition in
                    filterControl(for: definition)
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset", action: resetDefaults)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(collectValues())
                        dismiss()
                    }
                }
            }
        }
    }

    private func filterControl(for definition: FilterDefinition) -> AnyView {
        switch definition {
        case .header(let name):
            return AnyView(Text(name).font(.headline))
        case .separator:
            return AnyView(Divider())
        case .text(let key, let name, _):
            return AnyView(
                TextField(
                    name,
                    text: Binding(
                        get: { textValues[key] ?? "" },
                        set: { textValues[key] = $0 }
                    )
                )
            )
        case .checkbox(let key, let name, _):
            return AnyView(
                Toggle(
                    name,
                    isOn: Binding(
                        get: { checkboxValues[key] ?? false },
                        set: { checkboxValues[key] = $0 }
                    )
                )
            )
        case .triState(let key, let name, _):
            return AnyView(
                Button {
                    let current = triStateValues[key] ?? .ignore
                    triStateValues[key] = switch current {
                    case .ignore: .include
                    case .include: .exclude
                    case .exclude: .ignore
                    }
                } label: {
                    HStack {
                        Text(name)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(triStateLabel(triStateValues[key] ?? .ignore))
                            .font(.caption.bold())
                            .foregroundStyle(triStateColor(triStateValues[key] ?? .ignore))
                    }
                }
            )
        case .select(let key, let name, let options, _):
            return AnyView(
                Picker(
                    name,
                    selection: Binding(
                        get: { selectValues[key] ?? 0 },
                        set: { selectValues[key] = $0 }
                    )
                ) {
                    ForEach(Array(options.enumerated()), id: \.offset) { idx, label in
                        Text(label).tag(idx)
                    }
                }
            )
        case .sort(let key, let name, let options, _, _):
            return AnyView(
                VStack(alignment: .leading, spacing: 8) {
                    Picker(
                        name,
                        selection: Binding(
                            get: { sortValues[key]?.index ?? 0 },
                            set: { idx in
                                let asc = sortValues[key]?.ascending ?? false
                                sortValues[key] = (idx, asc)
                            }
                        )
                    ) {
                        ForEach(Array(options.enumerated()), id: \.offset) { idx, label in
                            Text(label).tag(idx)
                        }
                    }
                    Toggle(
                        "Ascending",
                        isOn: Binding(
                            get: { sortValues[key]?.ascending ?? false },
                            set: { asc in
                                let idx = sortValues[key]?.index ?? 0
                                sortValues[key] = (idx, asc)
                            }
                        )
                    )
                }
            )
        case .group(_, let name, let children):
            return AnyView(
                DisclosureGroup(name) {
                    ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                        filterControl(for: child)
                    }
                }
            )
        }
    }

    private func triStateLabel(_ state: TriStateValue) -> String {
        switch state {
        case .ignore: "Ignore"
        case .include: "Include"
        case .exclude: "Exclude"
        }
    }

    private func triStateColor(_ state: TriStateValue) -> Color {
        switch state {
        case .ignore: .secondary
        case .include: .green
        case .exclude: .red
        }
    }

    private func resetDefaults() {
        textValues = [:]
        checkboxValues = [:]
        triStateValues = [:]
        selectValues = [:]
        sortValues = [:]
        Self.seedDefaults(
            from: definitions,
            text: &textValues,
            checkbox: &checkboxValues,
            tri: &triStateValues,
            select: &selectValues,
            sort: &sortValues
        )
    }

    private func collectValues() -> [FilterValue] {
        var result: [FilterValue] = []
        Self.collect(
            from: definitions,
            text: textValues,
            checkbox: checkboxValues,
            tri: triStateValues,
            select: selectValues,
            sort: sortValues,
            into: &result
        )
        return result
    }

    private static func seedDefaults(
        from definitions: [FilterDefinition],
        text: inout [String: String],
        checkbox: inout [String: Bool],
        tri: inout [String: TriStateValue],
        select: inout [String: Int],
        sort: inout [String: (index: Int, ascending: Bool)]
    ) {
        for def in definitions {
            switch def {
            case .text(let key, _, let defVal):
                text[key] = defVal ?? ""
            case .checkbox(let key, _, let defVal):
                checkbox[key] = defVal ?? false
            case .triState(let key, _, let defVal):
                tri[key] = defVal ?? .ignore
            case .select(let key, _, _, let defIdx):
                select[key] = defIdx ?? 0
            case .sort(let key, _, _, let defIdx, let defAsc):
                sort[key] = (defIdx ?? 0, defAsc ?? false)
            case .group(_, _, let children):
                seedDefaults(from: children, text: &text, checkbox: &checkbox, tri: &tri, select: &select, sort: &sort)
            case .header, .separator:
                continue
            }
        }
    }

    private static func collect(
        from definitions: [FilterDefinition],
        text: [String: String],
        checkbox: [String: Bool],
        tri: [String: TriStateValue],
        select: [String: Int],
        sort: [String: (index: Int, ascending: Bool)],
        into result: inout [FilterValue]
    ) {
        for def in definitions {
            switch def {
            case .text(let key, _, _):
                if let val = text[key], !val.isEmpty {
                    result.append(.text(key: key, value: val))
                }
            case .checkbox(let key, _, _):
                result.append(.checkbox(key: key, value: checkbox[key] ?? false))
            case .triState(let key, _, _):
                result.append(.triState(key: key, value: tri[key] ?? .ignore))
            case .select(let key, _, _, _):
                result.append(.select(key: key, index: select[key] ?? 0))
            case .sort(let key, _, _, _, _):
                let pair = sort[key] ?? (0, false)
                result.append(.sort(key: key, index: pair.index, ascending: pair.ascending))
            case .group(_, _, let children):
                collect(from: children, text: text, checkbox: checkbox, tri: tri, select: select, sort: sort, into: &result)
            case .header, .separator:
                continue
            }
        }
    }
}
