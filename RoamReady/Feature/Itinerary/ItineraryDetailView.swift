//
//  ItineraryDetailView.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI

/// ONE TRIP. v1: an ordered list of stops, offline. Phase 7A: synced,
/// renamable, read-only for a viewer. Phase 7B: planned together:
///
///   - dates (calendar days in the city) and "Day 2 of 3 · Lisbon time";
///   - the stops grouped by day, each with its walk from the previous stop,
///     computed here (offline); a note and a day per stop;
///   - Optimize route / Split into days: the server proposes, you apply;
///   - Open in Maps (the whole trip, or one day);
///   - People (invite links, roles, leave) and Activity.
struct ItineraryDetailView: View {
    let itineraryId: String
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var model: ItineraryDetailViewModel
    @State private var showAdd = false
    @State private var showRename = false
    @State private var newTitle = ""
    @State private var showDates = false
    @State private var noteStop: ItineraryPlace?
    @State private var noteText = ""
    @State private var showLeave = false

    init(itineraryId: String) {
        self.itineraryId = itineraryId
        _model = State(initialValue: ItineraryDetailViewModel(itineraryId: itineraryId))
    }

    var body: some View {
        Group {
            if let itinerary = model.state.itinerary {
                tripList(itinerary)
            } else if model.state.isLoading {
                LoadingView(message: "Loading itinerary…")
            } else {
                EmptyStateView(systemImage: "questionmark.folder", title: "Itinerary Not Found")
            }
        }
        .navigationTitle(model.state.itinerary?.title ?? "Itinerary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .overlay {
            if model.state.isWorking { ProgressView().controlSize(.large) }
        }
        .task { await model.observe(environment: environment) }
        .task { await model.refreshActivity() }
        .refreshable { await model.refreshActivity() }
        .onChange(of: model.state.isClosed) { _, closed in if closed { dismiss() } }
        .sheet(isPresented: $showAdd) {
            AddPlaceSheet(places: model.state.addablePlaces) { place in model.add(place) }
        }
        .sheet(isPresented: $showDates) {
            TripDatesSheet(
                startDate: model.state.itinerary?.startDate,
                endDate: model.state.itinerary?.endDate,
                onSave: { model.setDates(start: $0, end: $1) },
                onClear: { model.clearDates() }
            )
        }
        .sheet(isPresented: Binding(get: { model.state.splitProposal != nil }, set: { if !$0 { model.dismissProposal() } })) {
            if let proposal = model.state.splitProposal {
                SplitProposalSheet(proposal: proposal, onApply: { model.applyProposal() }, onKeep: { model.dismissProposal() })
            }
        }
        .sheet(isPresented: Binding(get: { model.state.inviteLink != nil }, set: { if !$0 { model.dismissInvite() } })) {
            if let link = model.state.inviteLink {
                InviteLinkSheet(link: link, message: model.inviteMessage(link))
            }
        }
        .alert("Rename trip", isPresented: $showRename) {
            TextField("Trip title", text: $newTitle)
            Button("Save") { model.renameTrip(to: newTitle) }
            Button("Cancel", role: .cancel) {}
        }
        .alert(noteStop.map { "Note for \($0.name)" } ?? "Note", isPresented: Binding(get: { noteStop != nil }, set: { if !$0 { noteStop = nil } })) {
            TextField("e.g. Closed on Tuesdays", text: $noteText)
            Button("Save") { if let stop = noteStop { model.setNote(stop, note: noteText) } }
            Button("Cancel", role: .cancel) {}
        }
        .alert(optimizeTitle, isPresented: Binding(get: { model.state.optimizeProposal != nil }, set: { if !$0 { model.dismissProposal() } })) {
            Button("Apply") { model.applyProposal() }
            Button("Keep my order", role: .cancel) { model.dismissProposal() }
        } message: {
            Text(optimizeMessage)
        }
        .alert("Leave this trip?", isPresented: $showLeave) {
            Button("Leave", role: .destructive) { model.leave() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It will disappear from your devices. The owner can invite you again.")
        }
        .alert("Not saved", isPresented: Binding(get: { model.state.errorMessage != nil }, set: { if !$0 { model.dismissError() } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.state.errorMessage ?? "")
        }
        .alert(model.state.infoMessage ?? "", isPresented: Binding(get: { model.state.infoMessage != nil }, set: { if !$0 { model.dismissInfo() } })) {
            Button("OK", role: .cancel) {}
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Phase 7A: a VIEWER (a trip shared with them) only looks.
        if let itinerary = model.state.itinerary, itinerary.canEdit {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add place")
                    .disabled(model.state.addablePlaces.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newTitle = itinerary.title
                    showRename = true
                } label: { Image(systemName: "pencil") }
                    .accessibilityLabel("Rename trip")
            }
        }
    }

    // MARK: - The list

    private func tripList(_ itinerary: Itinerary) -> some View {
        List {
            summarySection(itinerary)
            if itinerary.canEdit || !itinerary.places.isEmpty {
                planSection(itinerary)
            }
            if itinerary.places.isEmpty {
                Section {
                    Text(itinerary.canEdit
                         ? "No stops yet. Tap + to add saved places from \(model.state.cityName)."
                         : "No stops yet.")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Color.secondaryText)
                }
            } else {
                ForEach(model.state.sections) { section in
                    daySection(section, itinerary: itinerary)
                }
            }
            peopleSection(itinerary)
            activitySection
        }
    }

    private func summarySection(_ itinerary: Itinerary) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(model.state.timingText).font(Theme.Font.headline)
                if let dates = model.state.datesText {
                    Text("\(dates) · \(model.state.cityName)").font(Theme.Font.caption).foregroundStyle(Theme.Color.secondaryText)
                } else {
                    Text(model.state.cityName).font(Theme.Font.caption).foregroundStyle(Theme.Color.secondaryText)
                }
                Text(model.state.routeText).font(Theme.Font.caption).foregroundStyle(Theme.Color.secondaryText)
                if !itinerary.isOwner {
                    Text("Shared with you · \(ItineraryDetailViewModel.roleName(itinerary.role).lowercased())")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Color.accent)
                }
            }
            .padding(.vertical, Theme.Spacing.xs)
        }
    }

    private func planSection(_ itinerary: Itinerary) -> some View {
        Section {
            if itinerary.canEdit {
                Button { showDates = true } label: {
                    Label(itinerary.startDate == nil ? "Add dates" : "Change dates", systemImage: "calendar")
                }
                Button { model.optimize() } label: { Label("Optimize route", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                    .disabled(itinerary.places.count < 3 || !model.state.isOnline)
                Button { model.splitDays() } label: { Label("Split into days", systemImage: "calendar.day.timeline.left") }
                    .disabled(model.state.dayCount < 2 || itinerary.places.isEmpty || !model.state.isOnline)
            }
            if let url = model.mapsURL(dayIndex: nil) {
                Button { openURL(url) } label: { Label("Open in Maps", systemImage: "map") }
            }
        } header: {
            Text("Plan")
        } footer: {
            if itinerary.canEdit && !model.state.isOnline {
                Text("Optimize and Split need a connection. Everything else works offline.")
            }
        }
    }

    private func daySection(_ section: DaySection, itinerary: Itinerary) -> some View {
        Section {
            ForEach(section.stops) { line in
                StopRow(
                    line: line,
                    canEdit: itinerary.canEdit,
                    dayCount: model.state.dayCount,
                    onToggleVisited: { model.toggleVisited(line.stop) },
                    onSetDay: { model.setDay(line.stop, day: $0) },
                    onEditNote: {
                        noteText = line.stop.note ?? ""
                        noteStop = line.stop
                    }
                )
                .swipeActions(edge: .trailing) {
                    if itinerary.canEdit {
                        Button(role: .destructive) { model.removeStop(line.stop) } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                }
            }
            .onMove(perform: itinerary.canEdit ? { offsets, destination in
                model.reorderWithinSection(section, from: offsets, to: destination)
            } : nil)
            if let route = section.routeText, section.stops.count < 2 {
                Text(route).font(Theme.Font.caption).foregroundStyle(Theme.Color.secondaryText)
            }
        } header: {
            HStack {
                Text(section.title)
                Spacer()
                if section.dayIndex != nil, section.stops.count > 0, let url = model.mapsURL(dayIndex: section.dayIndex) {
                    Button { openURL(url) } label: { Image(systemName: "map") }
                        .accessibilityLabel("Open \(section.title) in Maps")
                }
            }
        } footer: {
            if let route = section.routeText, section.stops.count >= 2 {
                Text(route)
            } else if section.id == "all" || section.id == "unscheduled", itinerary.canEdit {
                Text("Tap a stop to mark it visited. Use Edit to reorder, ⋯ for its day and note.")
            }
        }
    }

    private func peopleSection(_ itinerary: Itinerary) -> some View {
        Section("People") {
            if model.state.members.isEmpty {
                Text(model.state.isOnline ? "Only you, for now." : "Only you, for now (or offline).")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Color.secondaryText)
            }
            ForEach(model.state.members) { member in
                MemberRow(
                    member: member,
                    canManage: itinerary.isOwner && member.role != "OWNER",
                    onRole: { model.changeRole(member, to: $0) },
                    onRemove: { model.removeMember(member) }
                )
            }
            if itinerary.isOwner {
                Menu {
                    Button("Link for editors (can change the trip)") { model.createInvite(role: "EDITOR") }
                    Button("Link for viewers (can only look)") { model.createInvite(role: "VIEWER") }
                } label: {
                    Label("Invite people", systemImage: "person.badge.plus")
                }
                .disabled(!model.state.isOnline)
            } else {
                Button(role: .destructive) { showLeave = true } label: {
                    Label("Leave trip", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        }
    }

    private var activitySection: some View {
        Section("Activity") {
            if let message = model.state.activityMessage {
                Text(message).font(Theme.Font.caption).foregroundStyle(Theme.Color.secondaryText)
            }
            // The clock is an INPUT of the rows (TimelineView): an unchanged row
            // is not redrawn by SwiftUI, so a time read inside it would never age.
            // (One TimelineView PER ROW: around the ForEach it would make all the
            // lines a single list row.)
            ForEach(model.state.activity.prefix(20)) { item in
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.text).font(Theme.Font.body)
                        Text(RelativeTime.string(for: item.createdAt, relativeTo: context.date))
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Color.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Optimize

    private var optimizeTitle: String {
        guard let proposal = model.state.optimizeProposal else { return "" }
        return "Saves \(Distances.format(proposal.savedM, unit: model.state.distanceUnit)) of walking"
    }

    private var optimizeMessage: String {
        guard let proposal = model.state.optimizeProposal else { return "" }
        let walk = "~\(proposal.afterMinutes) min walk (\(Distances.format(proposal.afterWalkingM, unit: model.state.distanceUnit)))"
        return "\(walk)\n\n" + proposal.orderNames.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }
}

/// One stop: tap to tick it; ⋯ for its day and note.
private struct StopRow: View {
    let line: StopLine
    let canEdit: Bool
    let dayCount: Int
    let onToggleVisited: () -> Void
    let onSetDay: (Int?) -> Void
    let onEditNote: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Button(action: onToggleVisited) {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: line.stop.isVisited ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(line.stop.isVisited ? Theme.Color.online : Theme.Color.secondaryText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.stop.name)
                            .strikethrough(line.stop.isVisited)
                            .foregroundStyle(line.stop.isVisited ? Theme.Color.secondaryText : Theme.Color.primaryText)
                        if let leg = line.legText {
                            Label(leg, systemImage: "figure.walk")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Color.secondaryText)
                        }
                        if let note = line.stop.note {
                            Text(note)
                                .font(Theme.Font.caption)
                                .italic()
                                .foregroundStyle(Theme.Color.secondaryText)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canEdit)

            if canEdit {
                Menu {
                    if dayCount > 0 {
                        Picker("Day", selection: Binding(get: { line.stop.dayIndex }, set: { onSetDay($0) })) {
                            Text("Not scheduled").tag(Int?.none)
                            ForEach(1...dayCount, id: \.self) { day in
                                Text("Day \(day)").tag(Int?.some(day))
                            }
                        }
                    }
                    Button(line.stop.note == nil ? "Add a note" : "Edit note", systemImage: "note.text", action: onEditNote)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(Theme.Color.accent)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More for \(line.stop.name)")
            }
        }
    }
}

/// A person in the trip; the owner can change their role or remove them.
private struct MemberRow: View {
    let member: TripMember
    let canManage: Bool
    let onRole: (String) -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "person.crop.circle").foregroundStyle(Theme.Color.secondaryText)
            Text(member.name)
            Spacer()
            if canManage {
                Menu {
                    if member.role != "EDITOR" { Button("Make editor") { onRole("EDITOR") } }
                    if member.role != "VIEWER" { Button("Make viewer") { onRole("VIEWER") } }
                    Button("Hand the trip over (make owner)") { onRole("OWNER") }
                    Button("Remove from trip", role: .destructive, action: onRemove)
                } label: {
                    HStack(spacing: 4) {
                        Text(ItineraryDetailViewModel.roleName(member.role))
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(Theme.Font.caption)
                }
            } else {
                Text(ItineraryDetailViewModel.roleName(member.role))
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Color.secondaryText)
            }
        }
    }
}

/// The trip's dates: calendar days IN THE CITY. The pickers work in UTC so
/// the chosen day is the day stored, whatever this device's zone.
private struct TripDatesSheet: View {
    let onSave: (Date, Date) -> Void
    let onClear: () -> Void
    let hadDates: Bool
    @State private var start: Date
    @State private var end: Date
    @Environment(\.dismiss) private var dismiss

    init(startDate: String?, endDate: String?, onSave: @escaping (Date, Date) -> Void, onClear: @escaping () -> Void) {
        self.onSave = onSave
        self.onClear = onClear
        hadDates = startDate != nil
        let today = CivilDate(Date(), in: .current)
        let first = startDate.flatMap(CivilDate.init) ?? today
        let last = endDate.flatMap(CivilDate.init) ?? first.adding(days: 1)
        _start = State(initialValue: first.utcMidnight)
        _end = State(initialValue: last.utcMidnight)
    }

    private var dayCount: Int {
        let utc = TimeZone(identifier: "UTC")!
        return TripDays.dayCount(CivilDate(start, in: utc), CivilDate(end, in: utc))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("First day", selection: $start, displayedComponents: .date)
                    DatePicker("Last day", selection: $end, in: start..., displayedComponents: .date)
                } footer: {
                    Text(dayCount > TripDays.maxTripDays
                         ? "A trip can be up to \(TripDays.maxTripDays) days long."
                         : "\(dayCount) day\(dayCount == 1 ? "" : "s"), in the city's own calendar.")
                }
                if hadDates {
                    Section {
                        Button("Remove dates", role: .destructive) {
                            onClear()
                            dismiss()
                        }
                    }
                }
            }
            .environment(\.timeZone, TimeZone(identifier: "UTC")!)
            .onChange(of: start) { _, newStart in if end < newStart { end = newStart } }
            .navigationTitle("Trip dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(start, end)
                        dismiss()
                    }
                    .disabled(dayCount > TripDays.maxTripDays)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// The server's split into days: look, then apply or keep.
private struct SplitProposalSheet: View {
    let proposal: SplitDaysProposal
    let onApply: () -> Void
    let onKeep: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(proposal.days.enumerated()), id: \.offset) { index, names in
                    Section("Day \(index + 1)") {
                        if names.isEmpty {
                            Text("A free day").foregroundStyle(Theme.Color.secondaryText)
                        }
                        ForEach(Array(names.enumerated()), id: \.offset) { _, name in Text(name) }
                    }
                }
            }
            .navigationTitle("Split into days")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Keep mine") {
                        onKeep()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply()
                        dismiss()
                    }
                }
            }
        }
    }
}

/// A new invite link: share it now, it is shown only once.
private struct InviteLinkSheet: View {
    let link: String
    let message: String
    @State private var copied = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                Text("Anyone with this link can join for 7 days (5 people at most). It is shown only this once.")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Color.secondaryText)
                Text(link)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(Theme.Spacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.Color.secondaryText.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                ShareLink(item: message) {
                    Label("Share link", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    UIPasteboard.general.string = message
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "doc.on.doc").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Spacer()
            }
            .padding()
            .navigationTitle("Invite people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }
}

/// Sheet listing saved places that can be added to the itinerary.
private struct AddPlaceSheet: View {
    let places: [Place]
    let onAdd: (Place) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if places.isEmpty {
                    EmptyStateView(
                        systemImage: "checkmark.circle",
                        title: "All Set",
                        message: "Every saved place for this city is already on the itinerary."
                    )
                } else {
                    List(places) { place in
                        Button {
                            onAdd(place)
                            dismiss()
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                Image(systemName: place.category.systemImage)
                                    .foregroundStyle(Theme.Color.accent)
                                    .frame(width: 28)
                                Text(place.name)
                                Spacer(minLength: 0)
                                Image(systemName: "plus.circle.fill").foregroundStyle(Theme.Color.accent)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Add a Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        ItineraryDetailView(itineraryId: "preview")
            .environment(AppEnvironment.preview())
    }
}
