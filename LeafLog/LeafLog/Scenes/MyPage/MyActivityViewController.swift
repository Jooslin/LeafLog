//
//  MyActivityViewController.swift
//  LeafLog
//

import ReactorKit
import RxCocoa
import UIKit

final class MyActivityViewController: BaseViewController, View {
    private let myActivityView = MyActivityView()

    override func loadView() {
        view = myActivityView
    }

    func bind(reactor: CommunityReactor) {
        myActivityView.headerView.rx.backButtonTap
            .map { AppStep.pageBack }
            .bind(to: steps)
            .disposed(by: disposeBag)

        myActivityView.postSelected
            .map { AppStep.communityDetail(postID: $0.id) }
            .bind(to: steps)
            .disposed(by: disposeBag)

        rx.viewWillAppear
            .take(1)
            .map { _ in CommunityReactor.Action.viewWillAppear }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        myActivityView.refreshControl.rx.controlEvent(.valueChanged)
            .map { CommunityReactor.Action.refresh }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        reactor.state
            .map(\.isRefreshing)
            .distinctUntilChanged()
            .filter { !$0 }
            .asDriver(onErrorDriveWith: .empty())
            .drive { [weak self] _ in self?.myActivityView.refreshControl.endRefreshing() }
            .disposed(by: disposeBag)

        myActivityView.loadNextPage
            .map { CommunityReactor.Action.loadNextPage }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        myActivityView.segmentedControl.rx.selectedSegmentIndex
            .compactMap(MyActivityTab.init(rawValue:))
            .map { tab in
                CommunityReactor.Action.selectFeed(
                    scope: tab == .written ? .written : .commented,
                    ascending: reactor.currentState.ascending
                )
            }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        myActivityView.sortSelected
            .map { sort in
                CommunityReactor.Action.selectFeed(
                    scope: reactor.currentState.scope,
                    ascending: sort == .oldestFirst
                )
            }
            .bind(to: reactor.action)
            .disposed(by: disposeBag)

        myActivityView.emptyActionButtonTap
            .map { _ in
                reactor.currentState.scope == .written
                    ? AppStep.communityComposeCreate
                    : AppStep.communityTab
            }
            .bind(to: steps)
            .disposed(by: disposeBag)

        reactor.state
            .distinctUntilChanged { $0.feedRevision == $1.feedRevision }
            .asDriver(onErrorDriveWith: .empty())
            .drive { [weak self] state in
                self?.myActivityView.render(
                    posts: state.posts,
                    tab: state.scope == .written ? .written : .commented,
                    likedPostIDs: state.likedPostIDs,
                    authorNicknames: state.authorNicknames,
                    authorProfileImageURLs: state.authorProfileImageURLs,
                    postImageURLs: state.postImageURLs
                )
            }
            .disposed(by: disposeBag)

        reactor.state
            .map { $0.hasLoadedPosts && !$0.isLoadingPage && $0.posts.isEmpty }
            .distinctUntilChanged()
            .asDriver(onErrorDriveWith: .empty())
            .drive { [weak self] isVisible in
                self?.myActivityView.setEmptyStateVisible(isVisible)
            }
            .disposed(by: disposeBag)

        reactor.state
            .distinctUntilChanged { $0.scope == $1.scope && $0.ascending == $1.ascending }
            .asDriver(onErrorDriveWith: .empty())
            .drive { [weak self] state in
                self?.myActivityView.configureSortButton(
                    sort: state.ascending ? .oldestFirst : .latestFirst
                )
                self?.myActivityView.scrollToTop()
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
