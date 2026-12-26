import SwiftUI
import SwiftData
import NukeUI
import Nuke

struct CustomListsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CustomList.updatedAt, order: .reverse) private var lists: [CustomList]
    @Query private var memberships: [CustomListItem]
    @State private var showingCreate = false
    @State private var newListName = ""
    @State private var errorMessage: String?

    var body: some View {
        let membershipsByListID = Dictionary(grouping: memberships, by: \.listID)

        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .lastTextBaseline) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("YOUR COLLECTIONS")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(1.8)
                                .foregroundStyle(WatchlistColor.accent)
                            Text("My Lists")
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundStyle(WatchlistColor.primaryText)
                        }
                        Spacer()
                        Button {
                            showingCreate = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(WatchlistColor.background)
                                .frame(width: 38, height: 38)
                                .background(WatchlistColor.accent, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Create New List")
                    }
                    .padding(.horizontal, 20)

                    if lists.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "rectangle.stack")
                                .font(.system(size: 34, weight: .light))
                                .foregroundStyle(WatchlistColor.accent)
                            Text("Create Your First List")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText)
                            Text("Group movies and TV shows by theme, mood or who you want to watch with.")
                                .font(.system(size: 12))
                                .foregroundStyle(WatchlistColor.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 35)
                        .padding(.vertical, 70)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(lists) { list in
                                NavigationLink {
                                    CustomListDetailView(list: list)
                                } label: {
                                    listRow(list, memberships: membershipsByListID[list.id] ?? [])
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        delete(list)
                                    } label: {
                                        Label("Delete List", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                }
                .padding(.top, 18)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(isPresented: $showingCreate) {
            NavigationStack {
                ZStack {
                    WatchlistColor.background.ignoresSafeArea()
                    VStack(alignment: .leading, spacing: 14) {
                        Text("What would you like to name this list?")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                        TextField("e.g. Friday Night Thrillers", text: $newListName)
                            .textFieldStyle(.roundedBorder)
                        Spacer()
                    }
                    .padding(22)
                }
                .navigationTitle("New List")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingCreate = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") { createList() }
                            .disabled(newListName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .alert("Couldn’t Save", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "An unexpected error occurred.")
        }
    }

    private func listRow(_ list: CustomList, memberships listMemberships: [CustomListItem]) -> some View {
        // Match the detail screen: preview the three most recently added titles.
        let listItems = listMemberships.sorted { $0.dateAdded > $1.dateAdded }
        let count = listItems.count
        let previews = listItems.prefix(3)
        return HStack(spacing: 13) {
            HStack(spacing: -15) {
                ForEach(Array(previews)) { entry in
                    Group {
                        if let url = entry.mediaItem.posterURL {
                            LazyImage(url: url) { state in
                                if let image = state.image {
                                    image.resizable().scaledToFill()
                                } else if state.error != nil {
                                    artworkLoadFailurePlaceholder
                                } else {
                                    previewPlaceholder(entry)
                                }
                            }
                            .processors([ImageProcessors.Resize(size: CGSize(width: 126, height: 180), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
                        } else {
                            previewPlaceholder(entry)
                        }
                    }
                    .frame(width: 42, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(WatchlistColor.background, lineWidth: 2))
                }
                if previews.isEmpty {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(WatchlistColor.accent)
                        .frame(width: 48, height: 60)
                        .background(WatchlistColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                }
            }
            .frame(width: 82, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                Text(list.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .lineLimit(2)
                Text("\(count) TITLES")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(WatchlistColor.secondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(WatchlistColor.mutedText)
        }
        .padding(13)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private func previewPlaceholder(_ entry: CustomListItem) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: entry.mediaKind == "movie" ? "film" : "tv")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private func createList() {
        let name = newListName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        let list = CustomList(name: name)
        modelContext.insert(list)
        guard save() else {
            modelContext.delete(list)
            return
        }
        newListName = ""
        showingCreate = false
    }

    private func delete(_ list: CustomList) {
        let listMemberships = memberships.filter { $0.listID == list.id }

        for membership in listMemberships {
            modelContext.delete(membership)
        }
        modelContext.delete(list)

        do {
            try modelContext.save()
            errorMessage = nil
        } catch {
            let saveError = error.localizedDescription
            modelContext.insert(list)
            for membership in listMemberships {
                modelContext.insert(membership)
            }

            errorMessage = saveError
        }
    }

    @discardableResult
    private func save() -> Bool {
        do {
            try modelContext.save()
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

private struct CustomListDetailView: View {
    let list: CustomList
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [CustomListItem]
    @State private var errorMessage: String?
    @State private var showingRename = false
    @State private var renamedListName = ""

    init(list: CustomList) {
        self.list = list
        let listID = list.id
        _entries = Query(
            filter: #Predicate<CustomListItem> { $0.listID == listID },
            sort: \CustomListItem.dateAdded,
            order: .reverse
        )
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(list.name)
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("\(entries.count) movies and TV shows")
                            .font(.system(size: 11))
                            .foregroundStyle(WatchlistColor.secondaryText)
                    }
                    .padding(.horizontal, 20)

                    if entries.isEmpty {
                        Text("This list is empty. Add titles from their detail pages.")
                            .font(.system(size: 12))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .padding(22)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(entries) { entry in
                                NavigationLink(destination: MediaDetailView(item: entry.mediaItem)) {
                                    HStack(spacing: 12) {
                                        listPoster(entry)
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(entry.title)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(WatchlistColor.primaryText)
                                            Text(entry.mediaKind == "movie" ? "MOVIE" : "TV SHOW")
                                                .font(.system(size: 8, weight: .bold))
                                                .tracking(1)
                                                .foregroundStyle(WatchlistColor.mutedText)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10))
                                            .foregroundStyle(WatchlistColor.mutedText)
                                    }
                                    .padding(10)
                                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
                                    .contentShape(RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        removeEntry(entry)
                                    } label: {
                                        Label("Remove from List", systemImage: "minus.circle")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                }
                .padding(.top, 18)
                .padding(.bottom, 30)
            }
        }
.navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    renamedListName = list.name
                    showingRename = true
                } label: {
                    Image(systemName: "pencil").foregroundStyle(WatchlistColor.accent)
                }
                .accessibilityLabel("Rename List")
            }
        }
        .sheet(isPresented: $showingRename) {
            NavigationStack {
                ZStack {
                    WatchlistColor.background.ignoresSafeArea()
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Give this list a new name")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                        TextField("List name", text: $renamedListName)
                            .textFieldStyle(.roundedBorder)
                        Spacer()
                    }
                    .padding(22)
                }
                .navigationTitle("Rename List")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingRename = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { renameList() }
                            .disabled(renamedListName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .alert("Couldn’t Save", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "An unexpected error occurred.")
        }
    }

    @ViewBuilder
    private func listPoster(_ entry: CustomListItem) -> some View {
        if let url = entry.mediaItem.posterURL {
            LazyImage(url: url) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else if state.error != nil {
                    artworkLoadFailurePlaceholder
                } else {
                    posterPlaceholder(entry)
                }
            }
            .processors([ImageProcessors.Resize(size: CGSize(width: 144, height: 204), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
            .frame(width: 48, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 7))
        } else {
            posterPlaceholder(entry)
        }
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 14, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
            .frame(width: 48, height: 68)
    }

    private func posterPlaceholder(_ entry: CustomListItem) -> some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: entry.mediaKind == "movie" ? "film" : "tv")
                    .foregroundStyle(WatchlistColor.mutedText)
            }
            .frame(width: 48, height: 68)
    }

    private func removeEntry(_ entry: CustomListItem) {
        let previousUpdatedAt = list.updatedAt
        modelContext.delete(entry)
        list.updatedAt = .now
        do {
            try modelContext.save()
            errorMessage = nil
        } catch {
            let saveError = error.localizedDescription
            modelContext.insert(entry)
            list.updatedAt = previousUpdatedAt
            errorMessage = saveError
        }
    }

    private func renameList() {
        let newName = renamedListName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty else { return }
        let previousName = list.name
        let previousUpdatedAt = list.updatedAt
        list.name = newName
        list.updatedAt = .now
        do {
            try modelContext.save()
            errorMessage = nil
            showingRename = false
        } catch {
            let saveError = error.localizedDescription
            list.name = previousName
            list.updatedAt = previousUpdatedAt
            errorMessage = saveError
        }
    }

    private func save() {
        do {
            try modelContext.save()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
