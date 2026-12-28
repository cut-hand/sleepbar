import SwiftUI

private struct OwnerGroup: Identifiable {
    let owner: SleepOwner
    let items: [SleepEntry]
    var id: SleepOwner { owner }
    var height: CGFloat { 32 + CGFloat(items.count) * 23 + 7 }
}

struct BlockerPanel: View {
    @ObservedObject var model: Model
    private var strings: Strings { model.strings }
    private var groups: [OwnerGroup] {
        var result = [OwnerGroup]()
        for item in model.entries ?? [] {
            if result.last?.owner == item.owner, let last = result.popLast() {
                result.append(OwnerGroup(owner:last.owner,items:last.items+[item]))
            } else {
                result.append(OwnerGroup(owner:item.owner,items:[item]))
            }
        }
        return result
    }
    var body: some View {
        VStack(spacing:9) {
            HStack(spacing:8) {
                Button { model.stopListing() } label: {
                    Image(systemName:"chevron.left").font(.system(size:13,weight:.semibold))
                        .frame(width:23,height:24).contentShape(Rectangle())
                }.buttonStyle(.plain).help(strings[.back]).accessibilityLabel(strings[.back])
                Text(strings[.listTitle]).font(.system(size:15,weight:.semibold))
                Spacer()
                Button { model.refreshListing() } label: {
                    Image(systemName:"arrow.clockwise").font(.system(size:13,weight:.medium))
                        .frame(width:23,height:24).contentShape(Rectangle())
                }.buttonStyle(.plain).help(strings[.refresh]).accessibilityLabel(strings[.refresh])
            }
            if model.listFailed {
                state("exclamationmark.circle",strings[.listFailed])
            } else if let entries = model.entries {
                if entries.isEmpty {
                    state("checkmark.circle",strings[.empty])
                } else {
                    let list = groups
                    let height = list.reduce(CGFloat(0)) { $0 + $1.height }
                    HStack(spacing:3) {
                        Label(strings[.sleep],systemImage:"moon").labelStyle(.titleAndIcon)
                        Spacer().frame(width:6)
                        Label(strings[.screen],systemImage:"display")
                        Spacer()
                        Text(strings[.elapsed])
                    }.font(.system(size:11)).foregroundStyle(.secondary)
                    Divider()
                    ScrollView {
                        VStack(spacing:0) {
                            ForEach(list) { group in
                                VStack(alignment:.leading,spacing:0) {
                                    HStack(spacing:6) {
                                        if let url = group.owner.bundle {
                                            Image(nsImage:NSWorkspace.shared.icon(forFile:url.path))
                                                .resizable().scaledToFit().frame(width:21,height:21)
                                        } else {
                                            Image(systemName:group.owner.system ? "gearshape.fill" : "app.dashed")
                                                .frame(width:21,height:21).foregroundStyle(.secondary)
                                        }
                                        Text(group.owner.name).font(.system(size:13,weight:.semibold))
                                            .lineLimit(1).truncationMode(.middle).help(group.owner.name)
                                        if group.owner.system {
                                            Text(strings[.system]).font(.system(size:10)).foregroundStyle(.secondary)
                                        }
                                    }.frame(height:32)
                                    ForEach(group.items) { entry in
                                        HStack(spacing:5) {
                                            Image(systemName:entry.scope == .mac ? "moon" : "display")
                                                .frame(width:19).accessibilityLabel(strings[entry.scope.label])
                                            Text(entry.reason).lineLimit(1).truncationMode(.tail)
                                            Spacer(minLength:1)
                                            TimelineView(.periodic(from:.now,by:1)) { clock in
                                                Text(entry.duration(clock.date))
                                                    .font(.system(size:11.5,weight:.medium,design:.monospaced))
                                                    .fixedSize().foregroundStyle(.primary)
                                            }.layoutPriority(1)
                                        }.frame(height:23).font(.system(size:12))
                                        .help("\(strings[entry.scope.label]) · \(entry.reason)\n\(entry.details)")
                                    }
                                }.frame(maxWidth:.infinity,alignment:.leading)
                                .padding(.bottom,7)
                                .overlay(alignment:.bottom) { if group.id != list.last?.id { Divider() } }
                            }
                        }.padding(.trailing,3)
                    }.frame(height:min(height,326))
                }
            } else {
                state("clock",strings[.reading])
            }
        }
        .padding(.horizontal,14).padding(.vertical,13)
        .frame(width:Panel.width(strings.language)).fixedSize(horizontal:false,vertical:true)
    }
    private func state(_ icon:String,_ title:String) -> some View {
        VStack(spacing:9) {
            Image(systemName:icon).font(.system(size:21))
            Text(title).font(.system(size:12)).multilineTextAlignment(.center)
        }.foregroundStyle(.secondary).frame(height:86)
    }
}
