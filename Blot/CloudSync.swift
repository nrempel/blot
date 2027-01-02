#if canImport(CloudKit)
    import CloudKit
    import Foundation

    /// Stores sync records in one custom zone of the person's private CloudKit database.
    /// The container comes from the BLOT_ICLOUD_CONTAINER build setting. See docs/sync.md.
    struct CloudSyncBackend: SyncBackend {
        static let type = "BlotRecord"
        let container: CKContainer
        private let zone = CKRecordZone.ID(zoneName: "Workspace", ownerName: CKCurrentUserDefaultName)
        private var database: CKDatabase { container.privateCloudDatabase }

        /// Nil unless this build was configured and signed for iCloud.
        /// Creating a container without the entitlement would stop the app.
        static func container(in info: [String: Any]? = Bundle.main.infoDictionary) -> String? {
            guard let name = info?["BlotCloudContainer"] as? String, name.hasPrefix("iCloud."),
                name.count > 7, !name.contains("$")
            else { return nil }
            return name
        }

        init?(info: [String: Any]? = Bundle.main.infoDictionary) {
            guard let name = Self.container(in: info) else { return nil }
            container = CKContainer(identifier: name)
        }

        private static func failure(_ error: Error) -> SyncFailure {
            guard let error = error as? CKError else { return .other("unavailable") }
            switch error.code {
            case .notAuthenticated: return .noAccount
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited,
                .zoneBusy:
                return .offline
            case .quotaExceeded: return .quota
            case .changeTokenExpired: return .expiredCursor
            case .userDeletedZone, .zoneNotFound: return .erased
            case .missingEntitlement, .badContainer: return .notConfigured
            default: return .other("unavailable")
            }
        }

        func account() async throws -> String? {
            do {
                guard try await container.accountStatus() == .available else { return nil }
                return try await container.userRecordID().recordName
            } catch {
                let known = Self.failure(error)
                if known == .noAccount { return nil }
                throw known
            }
        }

        static func record(_ stored: CKRecord) -> SyncRecord? {
            guard let kind = (stored["kind"] as? String).flatMap(SyncRecord.Kind.init),
                kind.rawValue.count < stored.recordID.recordName.count,
                let id = UUID(
                    uuidString: String(stored.recordID.recordName.dropFirst(kind.rawValue.count + 1))),
                let channel = (stored["channel"] as? String).flatMap(UUID.init),
                let time = stored["time"] as? Int64,
                let device = (stored["device"] as? String).flatMap(UUID.init)
            else { return nil }
            return SyncRecord(
                kind: kind, id: id, channel: channel, stamp: SyncStamp(time: time, device: device),
                schema: Int(stored["schema"] as? Int64 ?? 1),
                deleted: (stored["deleted"] as? Int64 ?? 0) != 0,
                payload: stored.encryptedValues["payload"] as? Data ?? Data())
        }

        static func fill(_ stored: CKRecord, from record: SyncRecord) {
            stored["kind"] = record.kind.rawValue
            stored["channel"] = record.channel.uuidString
            stored["time"] = record.stamp.time
            stored["device"] = record.stamp.device.uuidString
            stored["schema"] = Int64(record.schema)
            stored["deleted"] = Int64(record.deleted ? 1 : 0)
            // Content only ever goes in an encrypted field.
            stored.encryptedValues["payload"] = record.deleted ? nil : record.payload
        }

        func changes(since cursor: Data?) async throws -> SyncPage {
            var token = try cursor.flatMap {
                try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
            }
            var records = [SyncRecord]()
            do {
                while true {
                    let page = try await database.recordZoneChanges(inZoneWith: zone, since: token)
                    for (_, result) in page.modificationResultsByID {
                        // A record that failed to download must be asked for again, so keep the old cursor.
                        if let record = Self.record(try result.get().record) { records.append(record) }
                    }
                    // Blot never deletes CloudKit records. It saves deletion markers.
                    token = page.changeToken
                    if !page.moreComing { break }
                }
            } catch {
                let known = Self.failure(error)
                // Before the first upload there is no zone yet. That is an empty copy.
                if known == .erased && cursor == nil { return SyncPage(records: [], cursor: nil) }
                throw known
            }
            let saved = try token.map {
                try NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
            }
            return SyncPage(records: records, cursor: saved)
        }

        func save(_ changes: [SyncChange]) async throws -> [SyncRecord] {
            guard !changes.isEmpty else { return [] }
            do {
                _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: [])
                let ids = changes.map { CKRecord.ID(recordName: $0.record.name, zoneID: zone) }
                let existing = try await database.records(for: ids)
                var rejected = [SyncRecord]()
                var saving = [CKRecord]()
                for (change, id) in zip(changes, ids) {
                    var stored: CKRecord
                    switch existing[id] {
                    case .success(let found)?:
                        guard let current = Self.record(found), current.stamp == change.base else {
                            if let current = Self.record(found) { rejected.append(current) }
                            continue
                        }
                        stored = found
                    case .failure(let error)?:
                        guard (error as? CKError)?.code == .unknownItem else { throw error }
                        stored = CKRecord(recordType: Self.type, recordID: id)
                    case nil:
                        stored = CKRecord(recordType: Self.type, recordID: id)
                    }
                    Self.fill(stored, from: change.record)
                    saving.append(stored)
                }
                guard !saving.isEmpty else { return rejected }
                let result = try await database.modifyRecords(
                    saving: saving, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false)
                for (_, outcome) in result.saveResults {
                    guard case .failure(let error) = outcome else { continue }
                    guard let conflict = error as? CKError, conflict.code == .serverRecordChanged,
                        let server = conflict.serverRecord, let current = Self.record(server)
                    else { throw error }
                    rejected.append(current)
                }
                return rejected
            } catch let known as SyncFailure {
                throw known
            } catch {
                throw Self.failure(error)
            }
        }

        func erase() async throws {
            do {
                try await database.deleteRecordZone(withID: zone)
            } catch {
                let known = Self.failure(error)
                if known != .erased { throw known }
            }
        }
    }
#endif
