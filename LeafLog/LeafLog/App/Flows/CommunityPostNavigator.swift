//
//  CommunityPostNavigator.swift
//  LeafLog
//
//  Created by 김주희 on 11/4/26.
//

import UIKit
import RxFlow
import ReactorKit

/// 현재 탭의 화면 스택에서 커뮤니티 상세 화면 열기
final class CommunityPostNavigator {
    private let navigationController: UINavigationController

    init(navigationController: UINavigationController) {
        self.navigationController = navigationController
    }

    func navigateToCompose(
        mode: CommunityComposeMode
    ) -> FlowContributors {
        let viewController = CommunityComposeViewController(mode: mode)
        viewController.reactor = CommunityComposeReactor(mode: mode)
        navigationController.pushViewController(viewController, animated: true)

        return .one(
            flowContributor: .contribute(
                withNextPresentable: viewController,
                withNextStepper: viewController
            )
        )
    }
    
    func navigateToDetail(postID: UUID) -> FlowContributors {
        let viewController = CommunityDetailViewController()
        viewController.hidesBottomBarWhenPushed = true
        viewController.reactor = CommunityDetailReactor(postID: postID)
        navigationController.pushViewController(viewController, animated: true)

        return .one(
            flowContributor: .contribute(
                withNextPresentable: viewController,
                withNextStepper: viewController
            )
        )
    }
    
    func navigateToMemberProfile(memberID: UUID) -> FlowContributors {
        let viewController = MemberProfileViewController(memberID: memberID)
        viewController.hidesBottomBarWhenPushed = true
        navigationController.pushViewController(viewController, animated: true)
        
        return .one(
            flowContributor: .contribute(
                withNextPresentable: viewController,
                withNextStepper: viewController
            )
        )
    }
    
    // 수정 완료 후 상세 화면으로 돌아가 내용 갱신하기
    func updateCommunityPostDetail(postID: UUID) -> FlowContributors {
        navigationController.popViewController(animated: true)
        
        let detailViewController = navigationController.viewControllers
            .compactMap { $0 as? CommunityDetailViewController }
            .last
        detailViewController?.refreshPostIfNeeded(postID: postID)
        
        return .none
    }
    
    // 삭제 완료 후 해당 상세 화면에서 나가기
    func deleteCommunityPostDetail(postID: UUID) -> FlowContributors {
        let deletedViewController = navigationController.viewControllers
            .compactMap { $0 as? CommunityDetailViewController }
            .last { $0.currentPostID == postID }
        
        if let deletedViewController {
            navigationController.popToViewController(
                deletedViewController,
                animated: false
            )
        }
        
        navigationController.popViewController(animated: true)
        
        return .none
    }
}
