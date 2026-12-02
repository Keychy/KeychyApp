//
//  BundleCreateView+Initialization.swift
//  Keychy
//
//  Created by 김서현 on 11/12/25.
//

import SwiftUI
import Nuke

// MARK: - 데이터 초기화
extension BundleCreateView {

    /// 초기 데이터 로딩
    func initializeData() async {
        await loadUserOwnedItems()
        // 시트 이미지 프리페칭 (백그라운드에서 Nuke 캐시에 미리 로드)
        prefetchSheetImages()
    }

    /// 배경/카라비너 썸네일을 Nuke 캐시에 미리 로드
    private func prefetchSheetImages() {
        let bgURLs = bundleVM.backgroundViewData.compactMap { URL(string: $0.background.backgroundImage) }
        let cbURLs = bundleVM.carabinerViewData.compactMap { URL(string: $0.carabiner.carabinerImage[0]) }
        let prefetcher = ImagePrefetcher()
        prefetcher.startPrefetching(with: bgURLs + cbURLs)
        bundleVM.imagePrefetcher = prefetcher
    }

    /// 화면이 다시 나타날 때 데이터 새로고침
    func refreshData() async {
        guard let _ = UserManager.shared.currentUser else {
            return
        }

        await bundleVM.refreshItemsKeepingSelection()
    }

    /// 사용자가 소유한 배경과 카라비너 아이템들을 로드
    func loadUserOwnedItems() async {
        guard let _ = UserManager.shared.currentUser else {
            return
        }

        let uid = UserManager.shared.userUID

        await bundleVM.fetchBackgroundsAndCarabiners()

        // 코인 충전 후 복귀 시 저장된 선택 복원
        bundleVM.restoreSelectionIfNeeded()

        // 배경 선택 (복원된 값이 없을 때만)
        if bundleVM.newSelectedBackground == nil {
            // 공방에서 미리 선택된 배경이 있으면 해당 배경 선택
            if let preSelectedId = bundleVM.preSelectedBackgroundId {
                bundleVM.newSelectedBackground = bundleVM.backgroundViewData.first { bg in
                    bg.background.id == preSelectedId
                }
                bundleVM.preSelectedBackgroundId = nil
            }
            // 미리 선택된 배경이 없으면 "퍼플키치"를 기본으로 선택
            if bundleVM.newSelectedBackground == nil {
                bundleVM.newSelectedBackground = bundleVM.backgroundViewData.first { bg in
                    bg.background.backgroundName == "퍼플 키치"
                } ?? bundleVM.backgroundViewData.first
            }
        }

        // 카라비너 선택 (복원된 값이 없을 때만)
        if bundleVM.newSelectedCarabiner == nil {
            // 공방에서 미리 선택된 카라비너가 있으면 해당 카라비너 선택
            if let preSelectedId = bundleVM.preSelectedCarabinerId {
                bundleVM.newSelectedCarabiner = bundleVM.carabinerViewData.first { cb in
                    cb.carabiner.id == preSelectedId
                }
                bundleVM.preSelectedCarabinerId = nil
            }
            // 미리 선택된 카라비너가 없으면 "웰컴 키치"를 기본으로 선택
            if bundleVM.newSelectedCarabiner == nil {
                bundleVM.newSelectedCarabiner = bundleVM.carabinerViewData.first { cb in
                    cb.carabiner.carabinerName == "웰컴 키치"
                } ?? bundleVM.carabinerViewData.first
            }
        }

        // 키링 데이터 로드
        await withCheckedContinuation { continuation in
            collectionVM.fetchUserCollectionData(uid: uid) { success in
                if success {
                    collectionVM.fetchUserKeyrings(uid: uid) { success in
                        if success {
                            bundleVM.keyring = collectionVM.keyring
                        }
                        continuation.resume()
                    }
                } else {
                    continuation.resume()
                }
            }
        }
    }
}
