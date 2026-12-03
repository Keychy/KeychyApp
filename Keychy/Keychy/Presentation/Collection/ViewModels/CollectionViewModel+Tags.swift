//
//  CollectionViewModel+Tags.swift
//  Keychy
//
//  Created by Jini on 11/3/25.
//

import SwiftUI
import FirebaseFirestore

enum TagUpdateError: Error {
    case tagNotFound
    case timeout
}

/// continuation을 한 번만 resume하기 위한 표시 (메인 액터에서만 접근)
final class ResumeOnce {
    private var claimed = false

    func claim() -> Bool {
        guard !claimed else { return false }
        claimed = true
        return true
    }
}

extension CollectionViewModel {
    
    // MARK: - 태그 이름 변경·삭제
    // User 문서와 키링 문서들을 WriteBatch 하나로 커밋 → 전부 반영되거나 전부 반영되지 않음

    /// 태그 이름 변경. 성공 여부 반환 (로딩 상태·타임아웃 토스트는 내부에서 처리)
    func renameTag(uid: String, oldName: String, newName: String) async -> Bool {
        await performTagUpdate {
            let db = Firestore.firestore()
            let userRef = db.collection("User").document(uid)
            let userData = try await userRef.getDocument().data() ?? [:]

            guard var tags = userData["tags"] as? [String],
                  let index = tags.firstIndex(of: oldName) else {
                throw TagUpdateError.tagNotFound
            }
            tags[index] = newName

            let keyringIds = userData["keyrings"] as? [String] ?? []
            let keyringDocs = try await self.fetchKeyringDocuments(ids: keyringIds, containing: oldName)

            let batch = db.batch()
            batch.updateData(["tags": tags], forDocument: userRef)
            for doc in keyringDocs {
                var keyringTags = doc.data()["tags"] as? [String] ?? []
                if let tagIndex = keyringTags.firstIndex(of: oldName) {
                    keyringTags[tagIndex] = newName
                }
                batch.updateData(["tags": keyringTags], forDocument: doc.reference)
            }
            try await batch.commit()
        }
    }

    /// 태그 삭제. 성공 여부 반환 (로딩 상태·타임아웃 토스트는 내부에서 처리)
    func deleteTag(uid: String, tagName: String) async -> Bool {
        await performTagUpdate {
            let db = Firestore.firestore()
            let userRef = db.collection("User").document(uid)
            let userData = try await userRef.getDocument().data() ?? [:]

            let keyringIds = userData["keyrings"] as? [String] ?? []
            let keyringDocs = try await self.fetchKeyringDocuments(ids: keyringIds, containing: tagName)

            let batch = db.batch()
            batch.updateData(["tags": FieldValue.arrayRemove([tagName])], forDocument: userRef)
            for doc in keyringDocs {
                batch.updateData(["tags": FieldValue.arrayRemove([tagName])], forDocument: doc.reference)
            }
            try await batch.commit()
        }
    }

    /// 보유 키링 중 해당 태그가 붙은 문서 조회 (Firestore `in` 쿼리는 10개 제한이라 나눠서 조회)
    /// shortcut: WriteBatch는 최대 500개 작업, 태그가 붙은 키링이 499개를 넘으면 배치를 나눠야 함
    private func fetchKeyringDocuments(ids: [String], containing tag: String) async throws -> [QueryDocumentSnapshot] {
        var documents: [QueryDocumentSnapshot] = []
        for start in stride(from: 0, to: ids.count, by: 10) {
            let chunk = Array(ids[start..<min(start + 10, ids.count)])
            let snapshot = try await Firestore.firestore().collection("Keyring")
                .whereField(FieldPath.documentID(), in: chunk)
                .whereField("tags", arrayContains: tag)
                .getDocuments()
            documents += snapshot.documents
        }
        return documents
    }

    /// 로딩 표시 + 타임아웃. 오프라인이면 Firestore 쓰기는 실패하지 않고 대기열에 쌓이므로 시간 제한이 필요
    private func performTagUpdate(_ work: @escaping @MainActor () async throws -> Void) async -> Bool {
        isUpdatingTag = true
        defer { isUpdatingTag = false }

        do {
            try await withTimeout(seconds: 10, operation: work)
            return true
        } catch TagUpdateError.timeout {
            ToastManager.shared.show()
            return false
        } catch {
            return false
        }
    }

    /// operation이 seconds 안에 끝나지 않으면 timeout 에러
    /// Firestore 요청은 취소에 반응하지 않아 TaskGroup으로는 기다림이 끝나지 않으므로, continuation을 먼저 끝난 쪽이 한 번만 resume
    private func withTimeout(seconds: Double, operation: @escaping @MainActor () async throws -> Void) async throws {
        let once = ResumeOnce()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Task {
                do {
                    try await operation()
                    if once.claim() { continuation.resume() }
                } catch {
                    if once.claim() { continuation.resume(throwing: error) }
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                if once.claim() { continuation.resume(throwing: TagUpdateError.timeout) }
            }
        }
    }

    // 태그 추가
    func addNewTag(uid: String, newTagName: String) {

        let db = Firestore.firestore()
        
        db.collection("User")
            .document(uid)
            .updateData([
                "tags": FieldValue.arrayUnion([newTagName])
            ]) { error in
                if let error = error {
                    print("태그 추가 실패: \(error.localizedDescription)")
                    return
                }
                
                print("Firestore에 태그 추가 완료: \(newTagName)")
                
            }
    }
}
