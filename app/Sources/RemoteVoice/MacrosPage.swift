import SwiftUI

/// Named macros: list on the left, steps editor on the right. Buttons use them via the "运行组合动作" action.
struct MacrosPage: View {
    @ObservedObject var model: SettingsModel
    @State private var search = ""
    @State private var selected: String?
    @State private var renaming = ""

    private var names: [String] {
        model.config.macros.keys.sorted().filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
    }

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
        .onAppear { if selected == nil { selected = names.first } }
    }

    // MARK: list

    private var list: some View {
        VStack(spacing: 10) {
            TextField(L("搜索组合动作"), text: $search).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(names, id: \.self) { name in
                        Button { selected = name } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).fontWeight(.semibold).lineLimit(1)
                                Text(L("\(model.config.macros[name]?.count ?? 0) 步")).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 8).fill(selected == name ? Color.accentColor.opacity(0.15) : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button { create() } label: { Label(L("新建"), systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
            HStack {
                Button { duplicate() } label: { Label(L("复制"), systemImage: "plus.square.on.square") }
                    .disabled(selected == nil)
                Spacer()
                Button(role: .destructive) { delete() } label: { Label(L("删除"), systemImage: "trash") }
                    .disabled(selected == nil)
            }
        }
        .padding(14)
    }

    // MARK: detail

    @ViewBuilder private var detail: some View {
        if let name = selected, let steps = model.config.macros[name] {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        TextField(L("名称"), text: $renaming, onCommit: { rename(name) })
                            .font(.title2.weight(.bold))
                            .textFieldStyle(.plain)
                            .onAppear { renaming = name }
                            .onChange(of: name) { renaming = $0 }
                        Spacer()
                        Button(L("测试运行")) {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { model.perform(.runMacro(name)) }
                        }
                            .help(L("2 秒后在当前最前面的 App 里执行，方便切回去观察效果"))
                    }
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(index + 1).").font(.headline).frame(width: 24, alignment: .trailing).padding(.top, 3)
                            ActionEditor(
                                action: Binding(get: { step }, set: { newValue in
                                    guard let newValue else { return }
                                    model.config.macros[name]?[index] = newValue
                                }),
                                macroNames: model.config.macros.keys.sorted().filter { $0 != name },
                                allowedKinds: ActionKind.allCases.filter { ![.unset, .pushToTalk, .macro].contains($0) })
                            VStack(spacing: 2) {
                                Button { move(name, index, -1) } label: { Image(systemName: "chevron.up") }.disabled(index == 0)
                                Button { move(name, index, 1) } label: { Image(systemName: "chevron.down") }.disabled(index == steps.count - 1)
                            }
                            .buttonStyle(.borderless)
                            Button(role: .destructive) { model.config.macros[name]?.remove(at: index) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.07)))
                    }
                    HStack {
                        Button { model.config.macros[name]?.append(.key("return")) } label: { Label(L("添加步骤"), systemImage: "plus") }
                        Button { model.config.macros[name]?.append(.delay(200)) } label: { Label(L("添加等待"), systemImage: "clock") }
                    }
                    Text(L("被以下按键使用")).font(.headline).padding(.top, 8)
                    let uses = usages(of: name)
                    if uses.isEmpty {
                        Text(L("还没有按键使用它")).foregroundStyle(.secondary)
                    } else {
                        ForEach(uses, id: \.self) { Text($0) }
                    }
                }
                .padding(24)
            }
        } else {
            Text(L("选择或新建一个组合动作")).foregroundStyle(.secondary).padding(24)
        }
    }

    // MARK: operations

    private func uniqueName(_ base: String) -> String {
        var name = base, i = 2
        while model.config.macros[name] != nil { name = "\(base) \(i)"; i += 1 }
        return name
    }

    private func create() {
        let name = uniqueName(L("新的组合动作"))
        model.config.macros[name] = [.key("cmd+a"), .delay(80), .key("cmd+c")]
        selected = name
    }

    private func duplicate() {
        guard let name = selected, let steps = model.config.macros[name] else { return }
        let copy = uniqueName(name + L(" 副本"))
        model.config.macros[copy] = steps
        selected = copy
    }

    private func delete() {
        guard let name = selected else { return }
        model.config.macros[name] = nil
        selected = names.first
    }

    private func rename(_ old: String) {
        let new = renaming.trimmingCharacters(in: .whitespaces)
        guard !new.isEmpty, new != old, model.config.macros[new] == nil, let steps = model.config.macros[old] else {
            renaming = old; return
        }
        var config = model.config
        config.macros[old] = nil
        config.macros[new] = steps
        // keep buttons that referenced the old name working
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
        model.config = config
        selected = new
    }

    private func move(_ name: String, _ index: Int, _ delta: Int) {
        guard var steps = model.config.macros[name], steps.indices.contains(index + delta) else { return }
        steps.swapAt(index, index + delta)
        model.config.macros[name] = steps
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
        return result
    }
}
