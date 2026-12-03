import SwiftUI

/// Named macros: list on the left (user order, stable ids), steps editor on the right.
/// Buttons use them via the "运行组合动作" action, which references the macro by name.
struct MacrosPage: View {
    @ObservedObject var model: SettingsModel
    @State private var search = ""
    @State private var selectedID: UUID?
    @State private var nameDraft = ""
    @State private var nameError: String?
    @FocusState private var nameFocused: Bool

    private var visible: [NamedMacro] {
        model.config.macros.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }
    private var selectedIndex: Int? { model.config.macros.firstIndex { $0.id == selectedID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L("组合动作")).font(.system(size: 26, weight: .bold))
                    Text("\(model.config.macros.count)").foregroundStyle(.secondary)
                }
                Text(L("保存后，到「按键映射」里给按键选择「组合动作」即可使用。")).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            Divider()
            HStack(spacing: 0) {
                list.frame(width: 280)
                Divider()
                detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .onAppear {
            if selectedIndex == nil { select(model.config.macros.first?.id) }
        }
    }

    // MARK: list

    private var list: some View {
        VStack(spacing: 10) {
            TextField(L("搜索组合动作"), text: $search).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(visible) { macro in
                        Button { select(macro.id) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(macro.name).fontWeight(.semibold).lineLimit(1)
                                Text(L("\(macro.steps.count) 步")).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .fill(selectedID == macro.id ? Color.accentColor.opacity(0.15) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button { create() } label: { Label(L("新建"), systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
            HStack {
                Button { duplicate() } label: { Label(L("复制"), systemImage: "plus.square.on.square") }
                    .disabled(selectedIndex == nil)
                Spacer()
                Button(role: .destructive) { delete() } label: { Label(L("删除"), systemImage: "trash") }
                    .disabled(selectedIndex == nil)
            }
        }
        .padding(14)
    }

    // MARK: detail

    @ViewBuilder private var detail: some View {
        if let index = selectedIndex {
            let macro = model.config.macros[index]
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 4) {
                            TextField(L("名称"), text: $nameDraft)
                                .font(.title2.weight(.bold))
                                .textFieldStyle(.roundedBorder)
                                .focused($nameFocused)
                                .onSubmit { commitName() }
                                .frame(maxWidth: 420)
                            if let nameError {
                                Text(nameError).font(.caption).foregroundStyle(.red)
                            } else if nameDraft != macro.name {
                                Text(L("按回车或点别处保存名称")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button(L("测试运行")) {
                            let name = macro.name
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { model.perform(.runMacro(name)) }
                        }
                        .help(L("2 秒后在当前最前面的 App 里执行，方便切回去观察效果"))
                    }
                    ForEach(Array(macro.steps.enumerated()), id: \.offset) { stepIndex, step in
                        stepRow(macroIndex: index, stepIndex: stepIndex, step: step, count: macro.steps.count)
                    }
                    HStack {
                        Button { mutate { $0.steps.append(.key("return")) } } label: { Label(L("添加步骤"), systemImage: "plus") }
                        Button { mutate { $0.steps.append(.delay(200)) } } label: { Label(L("添加等待"), systemImage: "clock") }
                    }
                    Text(L("被以下按键使用")).font(.headline).padding(.top, 8)
                    let uses = usages(of: macro.name)
                    if uses.isEmpty {
                        Text(L("还没有按键使用它")).foregroundStyle(.secondary)
                    } else {
                        ForEach(uses, id: \.self) { Text($0) }
                    }
                }
                .padding(24)
            }
            .onChange(of: nameFocused) { focused in if !focused { commitName() } }
        } else {
            Text(L("选择或新建一个组合动作")).foregroundStyle(.secondary).padding(24)
        }
    }

    private func stepRow(macroIndex: Int, stepIndex: Int, step: Action, count: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(stepIndex + 1).").font(.headline).frame(width: 24, alignment: .trailing).padding(.top, 3)
            ActionEditor(
                action: Binding(get: { step }, set: { newValue in
                    guard let newValue else { return }
                    mutate { if $0.steps.indices.contains(stepIndex) { $0.steps[stepIndex] = newValue } }
                }),
                macroNames: model.config.macros.map(\.name).filter { $0 != model.config.macros[macroIndex].name },
                allowedKinds: ActionKind.allCases.filter { ![.unset, .pushToTalk, .macro, .emojiWheel].contains($0) })
            VStack(spacing: 2) {
                Button { move(stepIndex, -1) } label: { Image(systemName: "chevron.up") }.disabled(stepIndex == 0)
                Button { move(stepIndex, 1) } label: { Image(systemName: "chevron.down") }.disabled(stepIndex == count - 1)
            }
            .buttonStyle(.borderless)
            Button(role: .destructive) { mutate { if $0.steps.indices.contains(stepIndex) { $0.steps.remove(at: stepIndex) } } } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.07)))
    }

    // MARK: operations

    private func select(_ id: UUID?) {
        if nameFocused { commitName() }
        selectedID = id
        nameDraft = model.config.macros.first { $0.id == id }?.name ?? ""
        nameError = nil
    }

    /// Edit the selected macro in place (by id, so concurrent list changes can't hit the wrong one).
    private func mutate(_ change: (inout NamedMacro) -> Void) {
        guard let index = selectedIndex else { return }
        var macro = model.config.macros[index]
        change(&macro)
        model.config.macros[index] = macro
    }

    private func uniqueName(_ base: String) -> String {
        var name = base, i = 2
        while model.config.macros.contains(where: { $0.name == name }) { name = "\(base) \(i)"; i += 1 }
        return name
    }

    private func create() {
        let macro = NamedMacro(name: uniqueName(L("新的组合动作")), steps: [.key("cmd+a"), .delay(80), .key("cmd+c")])
        search = ""
        model.config.macros.append(macro)
        select(macro.id)
        nameFocused = true
    }

    private func duplicate() {
        guard let index = selectedIndex else { return }
        let source = model.config.macros[index]
        let copy = NamedMacro(name: uniqueName(source.name + L(" 副本")), steps: source.steps)
        model.config.macros.insert(copy, at: index + 1)
        select(copy.id)
    }

    private func delete() {
        guard let index = selectedIndex else { return }
        model.config.macros.remove(at: index)
        let next = model.config.macros.indices.contains(index) ? model.config.macros[index] : model.config.macros.last
        select(next?.id)
    }

    private func commitName() {
        guard let index = selectedIndex else { return }
        let old = model.config.macros[index].name
        let new = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if new == old { nameError = nil; nameDraft = old; return }
        if new.isEmpty { nameError = L("名称不能为空"); return }
        if model.config.macros.contains(where: { $0.name == new && $0.id != selectedID }) {
            nameError = L("已经有同名的组合动作"); return
        }
        nameError = nil
        var config = model.config
        config.macros[index].name = new
        // keep buttons, swipes and other macros that referenced the old name working
        func fix(_ a: Action?) -> Action? { a == .runMacro(old) ? .runMacro(new) : a }
        func fix(_ b: ButtonBinding) -> ButtonBinding {
            var b = b; b.tap = fix(b.tap); b.doubleTap = fix(b.doubleTap); b.hold = fix(b.hold); return b
        }
        config.buttons = config.buttons.mapValues(fix)
        for id in Array(config.apps.keys) {
            let fixed = (config.apps[id]?.buttons ?? [:]).mapValues(fix)
            config.apps[id]?.buttons = fixed
        }
        config.touch.swipe = config.touch.swipe.mapValues { fix($0) ?? $0 }
        config.macros = config.macros.map { m in
            var m = m; m.steps = m.steps.map { fix($0) ?? $0 }; return m
        }
        model.config = config      // one change → one save
        nameDraft = new
    }

    private func move(_ index: Int, _ delta: Int) {
        mutate { m in
            guard m.steps.indices.contains(index + delta) else { return }
            m.steps.swapAt(index, index + delta)
        }
    }

    private func usages(of name: String) -> [String] {
        var result: [String] = []
        func check(_ profile: String, _ buttons: [String: ButtonBinding]) {
            for button in RemoteButton.displayOrder {
                guard let b = buttons[button.rawValue] else { continue }
                for (title, a) in [(L("单击"), b.tap), (L("双击"), b.doubleTap), (L("长按"), b.hold)] where a == .runMacro(name) {
                    result.append("\(profile) · \(button.shortTitle) · \(title)")
                }
            }
        }
        check(L("默认方案"), model.config.buttons)
        for id in model.config.apps.keys.sorted() {
            check(model.config.apps[id]?.name ?? id, model.config.apps[id]?.buttons ?? [:])
        }
        for (dir, a) in model.config.touch.swipe where a == .runMacro(name) { result.append(L("触控板 · 滑动 \(dir)")) }
        for m in model.config.macros where m.name != name && m.steps.contains(.runMacro(name)) {
            result.append(L("组合动作「\(m.name)」"))
        }
        return result
    }
}
