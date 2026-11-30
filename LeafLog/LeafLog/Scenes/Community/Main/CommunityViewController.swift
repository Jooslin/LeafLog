//
//  CommunityViewController.swift
//  LeafLog
//
//  Created by 김주희 on 8/19/26.
//

import ReactorKit
import RxCocoa
import UIKit

final class CommunityViewController: BaseViewController, View {
    private let communityView = CommunityView()

    override func loadView() {
        view = communityView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tabBarController?.tabBar.isHidden = false
    }

    func bind(reactor: CommunityReactor) {
        bindAction(reactor: reactor)
        bindState(reactor: reactor)
    }

    private func bindAction(reactor: CommunityReactor) {
        rx.viewWillAppear
            .take(1)
            .map { _ in CommunityReactor.Action.viewWillAppear }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        rx.viewWillAppear
            .skip(1)
            .map { _ in CommunityReactor.Action.refreshUnreadNotificationState }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        NotificationCenter.default.rx.notification(.leafLogRemoteNotificationReceived)
            .map { _ in CommunityReactor.Action.remoteNotificationReceived }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        NotificationCenter.default.rx.notification(.leafLogNotificationReadStateChanged)
            .map { _ in CommunityReactor.Action.refreshUnreadNotificationState }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        communityView.rx.categorySelected
            .map(CommunityReactor.Action.selectCategory)
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        communityView.rx.refresh
            .map { CommunityReactor.Action.refresh }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        communityView.rx.loadNextPage
            .map { CommunityReactor.Action.loadNextPage }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        communityView.rx.writeButtonTap
            .map { AppStep.communityComposeCreate }
            .bind(to: steps)
            .disposed(by: disposeBag)
        
        communityView.rx.postSelected
            .map { AppStep.communityDetail(postID: $0.id) }
            .bind(to: steps)
            .disposed(by: disposeBag)
        
        communityView.titleView.rx.rightButtonTap
            .map { AppStep.alarmCenter }
            .bind(to: steps)
            .disposed(by: disposeBag)
    }

    private func bindState(reactor: CommunityReactor) {
        reactor.state
            .map { $0.hasLoadedPosts && !$0.isLoadingPage && $0.posts.isEmpty }
            .distinctUntilChanged()
            .asDriver(onErrorDriveWith: .empty())
            .drive { [weak self] isVisible in
                self?.communityView.setEmptyStateVisible(isVisible)
            }
            .disposed(by: disposeBag)

        reactor.state
            .distinctUntilChanged { $0.feedRevision == $1.feedRevision }
            .map {
                (
                    $0.posts,
                    $0.likedPostIDs,
                    $0.authorNicknames,
                    $0.authorProfileImageURLs,
                    $0.postImageURLs
                )
            }
            .asDriver(onErrorDriveWith: .empty())
            .drive {
                [weak self] posts,
                likedPostIDs,
                authorNicknames,
                authorProfileImageURLs,
                postImageURLs in
                self?.communityView.render(
                    posts: posts,
                    likedPostIDs: likedPostIDs,
                    authorNicknames: authorNicknames,
                    authorProfileImageURLs: authorProfileImageURLs,
                    postImageURLs: postImageURLs
                )
            }
            .disposed(by: disposeBag)

        reactor.state
            .map(\.selectedCategory)
            .distinctUntilChanged()
            .asDriver(onErrorDriveWith: .empty())
            .drive { [weak self] category in
                self?.communityView.selectCategory(category)
            }
            .disposed(by: disposeBag)

        reactor.state
            .map(\.hasUnreadNotification)
            .distinctUntilChanged()
            .asDriver(onErrorDriveWith: .empty())
            .drive { [weak self] hasUnreadNotification in
                self?.communityView.configureAlarmButton(
                    hasUnreadNotification: hasUnreadNotification
                )
            }
            .disposed(by: disposeBag)

        reactor.state
            .map(\.isRefreshing)
            .distinctUntilChanged()
            .asDriver(onErrorDriveWith: .empty())
            .drive { [weak self] isRefreshing in
                self?.communityView.setRefreshing(isRefreshing)
            }
            .disposed(by: disposeBag)

        reactor.pulse(\.$errorMessage)
            .compactMap { $0 }
            .asDriver(onErrorDriveWith: .empty())
            .drive { [weak self] message in
                self?.steps.accept(AppStep.alert("오류", message))
            }
            .disposed(by: disposeBag)
    }
}
