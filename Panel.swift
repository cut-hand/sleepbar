import SwiftUI

struct Panel: View {
    @ObservedObject var model: Model
    @FocusState private var focus: Setting?
    private var strings: Strings { model.strings }
    static func width(_ language: AppLanguage) -> CGFloat {
        switch language {
        case .simplified, .traditional: 260
        case .en, .ko: 288
        default: 320
        }
    }
    static let presets = [5,10,15,30,60]

    var body: some View {
        if model.listing {
            BlockerPanel(model:model)
        } else {
            controls
        }
    }

    private var controls: some View {
        VStack(spacing:9) {
            header.padding(.horizontal,3)
            if model.current != nil {
                VStack(spacing:0) {
                    row(.display)
                    Divider().padding(.leading,38)
                    row(.mac)
                }.padding(.horizontal,2)
            } else {
                Button(strings[.retry]) { model.load(model.reader()) }
            }
            Button {
                focus = nil
                model.startListing()
            } label: {
                HStack(spacing:7) {
                    Image(systemName:"eye").font(.system(size:14,weight:.medium))
                        .frame(width:29,height:29).background(.quaternary,in:Circle())
                    Text(strings[.blockers]).font(.system(size:13,weight:.medium))
                    Spacer()
                    Image(systemName:"chevron.right").font(.system(size:11,weight:.semibold))
                        .foregroundStyle(.secondary).frame(width:20)
                }.padding(.horizontal,2).frame(height:42)
                 .contentShape(Rectangle())
                 .overlay(alignment:.top) { Color(nsColor:.separatorColor).frame(height:0.5).padding(.leading,40) }
            }.buttonStyle(.plain).padding(.top,-9)
             .accessibilityIdentifier("blockers").accessibilityLabel(strings[.blockers])
            if let message {
                Text(message)
                    .font(.system(size:12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.horizontal,3)
            }
            HStack(spacing:10) {
                Button {
                    model.sleepNow()
                } label: {
                    HStack(spacing:5) {
                        Image(systemName:"power").font(.system(size:12,weight:.medium))
                        Text(strings[.displayNow])
                    }.frame(maxWidth:.infinity,minHeight:23)
                }.buttonStyle(.bordered)
                    .help(strings[.displayHelp])
                    .accessibilityIdentifier("displayNow")
                Button { Task { await model.apply() } } label: {
                    Text(model.success ? strings[.applied] : strings[.apply])
                        .frame(minWidth:48,minHeight:23)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return,modifiers:.command)
                .disabled(!model.canSave)
            }.controlSize(.regular).roundedControls()
        }
        .padding(.horizontal,14).padding(.vertical,13)
        .frame(width:Self.width(strings.language))
        .fixedSize(horizontal:false,vertical:true)
        .disabled(model.busy)
    }

    private var message: String? {
        if let notice = model.notice { return strings[notice] }
        if model.busy { return strings[.waiting] }
        if model.current == nil { return strings[.readFailed] }
        guard let value = model.desired else { return strings[.invalid] }
        return value.sleepsFirst ? strings[.sleepsFirst] : nil
    }

    private var header: some View {
        HStack(spacing:8) {
            Text("SleepBar").font(.system(size:15,weight:.semibold))
            Spacer(minLength:3)
            if let source = model.current?.source {
                HStack(spacing:4) {
                    Image(systemName:source.symbol)
                    Text(strings[source.label])
                }.font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary)
            }
            Menu {
                Picker(selection: $model.language) {
                    Text(strings[.automatic]).tag(AppLanguage?.none)
                    Divider()
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.name).tag(Optional(language))
                    }
                } label: {
                    Label(strings[.language], systemImage: "globe")
                }.pickerStyle(.menu)
                Divider()
                Toggle(strings[.showTimes],isOn:$model.showTimes)
                Button(strings[.reload]) { model.load(model.reader()) }
                Divider()
                Button(strings[model.serviceInstalled ? .repairAccess : .installAccess]) {
                    model.manageService(remove:false)
                }
                if model.serviceInstalled {
                    Button(strings[.removeAccess]) { model.manageService(remove:true) }
                }
                Divider()
                Button(strings[.quit]) { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: { Image(systemName:"ellipsis.circle").font(.system(size:15)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .fixedSize().help(strings[.more]).accessibilityLabel(strings[.more])
        }
    }

    private func row(_ key: Setting) -> some View {
        HStack(spacing:7) {
            Image(systemName:key.symbol)
                .font(.system(size:14,weight:.medium))
                .foregroundStyle(.primary)
                .frame(width:29,height:29)
                .background(.quaternary,in:Circle())
            Text(strings[key.label]).font(.system(size:13,weight:.medium)).fixedSize()
            Spacer(minLength:0)
            HStack(spacing:4) {
                if model.inputs[key] != nil {
                    TextField("",text:Binding(get:{model.inputs[key] ?? ""},set:{ value in
                        guard let previous = model.inputs[key], previous != value else { return }
                        model.clearNotice()
                        model.inputs[key] = value
                    }))
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .textFieldStyle(.roundedBorder)
                    .focused($focus,equals:key)
                    .frame(width:54).accessibilityLabel(strings[key == .display ? .displayInput : .macInput])
                    .onAppear { focus = key }
                    .onSubmit {
                        if model.finishEditing(key) { focus = nil }
                    }
                    Text(strings[.minutes]).font(.system(size:12)).fixedSize()
                } else {
                    Button {
                        model.choose(key,nil)
                        DispatchQueue.main.async { focus = key }
                    } label: {
                        Text(strings.time(model.draft[key]))
                            .monospacedDigit()
                            .frame(minWidth:58, minHeight:28, alignment:.trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(strings[.customHelp])
                    .accessibilityLabel("\(strings[key.label]) · \(strings.time(model.draft[key]))")
                    .accessibilityHint(strings[.customHint])
                    .accessibilityIdentifier(key.rawValue + ".edit")
                }
                Menu {
                    ForEach(Self.presets,id: \.self) { option(key,$0) }
                    Divider()
                    option(key,0)
                } label: {
                    Image(systemName:"chevron.down")
                        .font(.system(size:10,weight:.semibold))
                        .frame(width:19,height:24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help(strings[.presets])
                .accessibilityLabel(strings[key == .display ? .displayPresets : .macPresets])
                .accessibilityIdentifier(key.rawValue + ".presets")
            }
        }.frame(height:44)
    }

    private func option(_ key:Setting,_ n:Int) -> some View {
        Button {
            if focus == key { focus = nil }
            model.choose(key,n)
        } label: {
            if model.minutes(key) == n {
                Label(strings.time(n),systemImage:"checkmark")
            } else { Text(strings.time(n)) }
        }
    }
}

private extension View {
    @ViewBuilder func roundedControls() -> some View {
        if #available(macOS 14.0, *) { buttonBorderShape(.capsule) }
        else { self }
    }
}
