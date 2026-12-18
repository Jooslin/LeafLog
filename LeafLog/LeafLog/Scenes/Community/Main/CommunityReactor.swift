//
//  CommunityReactor.swift
//  LeafLog
//
//  Created by 김주희 on 8/19/26.
//

import Dependencies
import Foundation
import OSLog
import ReactorKit
import RxCocoa

final class CommunityReactor: Reactor {
    enum Action {
        case viewWillAppear
        case refresh
        case loadNextPage
        case selectCategory(PostCategory?)
        case selectFeed(scope: CommunityFeedScope, ascending: Bool)
        case refreshUnreadNotificationState
        case remoteNotificationReceived
    }

    enum Mutation {
        case postCreated
        case postDeleted(UUID)
        case beginPage(UUID, category: PostCategory?, scope: CommunityFeedScope, ascending: Bool, isRefreshing: Bool)
        case pageFailed(UUID, String)
        case setPosts(
            requestID: UUID,
            isFirstPage: Bool,
            posts: [CommunityPost],
            likedPostIDs: Set<UUID>,
            authorNicknames: [UUID: String],
            authorProfileImageURLs: [UUID: URL],
            postImageURLs: [UUID: URL]
        )
        case beginUnreadCheck(UUID)
        case finishUnreadCheck(UUID, Bool?)
        case markNotificationUnread
        case setErrorMessage(String)
    }

    struct State {
        var scope: CommunityFeedScope = .all
        var ascending = false
        var selectedCategory: PostCategory?
        var posts: [CommunityPost] = []
        var likedPostIDs: Set<UUID> = []
        var authorNicknames: [UUID: String] = [:]
        var authorProfileImageURLs: [UUID: URL] = [:]
        var postImageURLs: [UUID: URL] = [:]
        var hasUnreadNotification = false
        var activeUnreadRequestID: UUID?
        var isRefreshing = false
        var activeRequestID: UUID?
        var isLoadingPage = false
        var hasLoadedPosts = false
        var hasEmptyPageError = false
        var needsFeedRefresh = true
        var nextCursor: CommunityPostCursor?
        var hasMorePages = true
        var feedRevision = 0
        @Pulse var errorMessage: String?
    }

    private static let pageSize = 20
    let initialState: State

    init(scope: CommunityFeedScope = .all) {
        initialState = State(scope: scope)
    }

    @Dependency(\.communityPostDBManager) private var communityPostDBManager
    @Dependency(\.notificationDBManager) private var notificationDBManager
    @Dependency(\.supabaseManager) private var supabaseManager
    private let logger = Logger(subsystem: "LeafLog", category: "CommunityReactor")

    func transform(mutation: Observable<Mutation>) -> Observable<Mutation> {
        let notifications = NotificationCenter.default.rx
        let created = notifications.notification(.communityPostCreated)
            .map { _ in Mutation.postCreated }
        let deleted = notifications.notification(.communityPostDeleted)
            .compactMap { $0.object as? UUID }
            .map(Mutation.postDeleted)

        return .merge(mutation, Observable.merge(created, deleted).observe(on: MainScheduler.instance))
    }

    func mutate(action: Action) -> Observable<Mutation> {
        switch action {
        case .viewWillAppear:
            let reload = currentState.needsFeedRefresh && !currentState.isLoadingPage
            return .merge(
                reload ? loadPage(reset: true, category: currentState.selectedCategory) : .empty(),
                currentState.scope == .all ? refreshUnreadNotificationState() : .empty()
            )

        case .refresh:
            return loadPage(
                reset: true,
                category: currentState.selectedCategory,
                isRefreshing: true
            )

        case .loadNextPage:
            guard !currentState.needsFeedRefresh, !currentState.isLoadingPage, currentState.hasMorePages else {
                return .empty()
            }
            return loadPage(reset: false, category: currentState.selectedCategory)

        case .refreshUnreadNotificationState:
            return refreshUnreadNotificationState()

        case .selectCategory(let category):
            guard category != currentState.selectedCategory else { return .empty() }
            return loadPage(reset: true, category: category)

        case let .selectFeed(scope, ascending):
            guard scope != currentState.scope || ascending != currentState.ascending else {
                return .empty()
            }
            return loadPage(reset: true, category: nil, scope: scope, ascending: ascending)

        case .remoteNotificationReceived:
            return .just(.markNotificationUnread)
        }
    }

    func reduce(state: State, mutation: Mutation) -> State {
        var newState = state

        switch mutation {
        case .postCreated, .postDeleted:
            // 진행 중이던 요청이 삭제된 글을 다시 표시하지 않도록 무효화합니다.
            newState.activeRequestID = nil
            newState.isLoadingPage = false
            newState.isRefreshing = false
            newState.needsFeedRefresh = true
            if case let .postDeleted(id) = mutation, state.posts.contains(where: { $0.id == id }) {
                newState.posts.removeAll { $0.id == id }
                newState.likedPostIDs.remove(id)
                newState.postImageURLs[id] = nil
                newState.feedRevision += 1
            }

        case let .beginPage(requestID, category, scope, ascending, isRefreshing):
            if category != state.selectedCategory || scope != state.scope || ascending != state.ascending {
                newState.posts = []
                newState.likedPostIDs = []
                newState.authorNicknames = [:]
                newState.authorProfileImageURLs = [:]
                newState.postImageURLs = [:]
                newState.nextCursor = nil
                newState.hasMorePages = true
                newState.hasLoadedPosts = false
                newState.feedRevision += 1
            }
            newState.scope = scope
            newState.ascending = ascending
            newState.selectedCategory = category
            newState.activeRequestID = requestID
            newState.hasEmptyPageError = false
            newState.isLoadingPage = true
            newState.isRefreshing = isRefreshing

        case let .setPosts(
            requestID,
            isFirstPage,
            posts,
            likedPostIDs,
            authorNicknames,
            authorProfileImageURLs,
            postImageURLs
        ):
            // 새로고침이나 카테고리 변경 전에 시작한 요청의 응답은 무시
            guard state.activeRequestID == requestID else { return state }
            if isFirstPage {
                newState.needsFeedRefresh = false
                newState.posts = posts
                newState.likedPostIDs = likedPostIDs
                newState.authorNicknames = authorNicknames
                newState.authorProfileImageURLs = authorProfileImageURLs
                newState.postImageURLs = postImageURLs
            } else {
                var existingIDs = Set(state.posts.map(\.id))
                newState.posts += posts.filter { existingIDs.insert($0.id).inserted }
                newState.likedPostIDs.formUnion(likedPostIDs)
                newState.authorNicknames.merge(authorNicknames) { _, new in new }
                newState.authorProfileImageURLs.merge(authorProfileImageURLs) { _, new in new }
                newState.postImageURLs.merge(postImageURLs) { _, new in new }
            }
            // 중복 제거 전 응답의 마지막 게시글을 다음 조회 기준으로 사용합니다.
            if isFirstPage || !posts.isEmpty {
                newState.nextCursor = posts.last?.cursor
            }
            newState.hasLoadedPosts = true
            newState.hasMorePages = posts.count == Self.pageSize
            newState.activeRequestID = nil
            newState.isLoadingPage = false
            newState.isRefreshing = false
            newState.feedRevision += 1

        case let .pageFailed(requestID, message):
            guard state.activeRequestID == requestID else { return state }
            newState.activeRequestID = nil
            newState.isLoadingPage = false
            newState.isRefreshing = false
            newState.hasEmptyPageError = state.posts.isEmpty
            if !newState.hasEmptyPageError || state.scope == .all {
                newState.errorMessage = message
            }

        case let .beginUnreadCheck(requestID):
            newState.activeUnreadRequestID = requestID

        case let .finishUnreadCheck(requestID, hasUnread):
            guard state.activeUnreadRequestID == requestID else { return state }
            newState.activeUnreadRequestID = nil
            if let hasUnread {
                newState.hasUnreadNotification = hasUnread
            }

        case .markNotificationUnread:
            // 푸시 수신 전에 시작된 조회 결과는 무시합니다.
            newState.activeUnreadRequestID = nil
            newState.hasUnreadNotification = true

        case .setErrorMessage(let message):
            newState.errorMessage = message
        }

        return newState
    }

    private func loadPage(
        reset: Bool,
        category: PostCategory?,
        isRefreshing: Bool = false,
        scope: CommunityFeedScope? = nil,
        ascending: Bool? = nil
    ) -> Observable<Mutation> {
        let requestID = UUID()
        let cursor = reset ? nil : currentState.nextCursor
        let scope = scope ?? currentState.scope
        let ascending = ascending ?? currentState.ascending
        return .concat(
            .just(.beginPage(requestID, category: category, scope: scope, ascending: ascending, isRefreshing: isRefreshing)),
            fetchPosts(requestID: requestID, cursor: cursor, category: category, scope: scope, ascending: ascending)
        )
    }

    private func fetchPosts(
        requestID: UUID,
        cursor: CommunityPostCursor?,
        category: PostCategory?,
        scope: CommunityFeedScope,
        ascending: Bool
    ) -> Observable<Mutation> {
        Single<CommunityFeedResult>.create {
            [communityPostDBManager, supabaseManager, logger] in
            let posts = try await communityPostDBManager.fetchPosts(
                limit: Self.pageSize,
                after: cursor,
                category: category,
                scope: scope,
                ascending: ascending
            )
            let likedPostIDs = try await communityPostDBManager.fetchLikedPostIDs(
                postIDs: posts.map(\.id)
            )
            let publicProfiles = try await communityPostDBManager.fetchPublicProfiles(
                authorIDs: posts.map(\.authorID)
            )
            let authorNicknames = publicProfiles.compactMapValues(\.nickname)
            let authorProfileImageURLs = await communityPostDBManager
                .resolvePublicProfileImageURLs(profiles: publicProfiles)

            var postImageURLs: [UUID: URL] = [:]
            for post in posts {
                guard let imagePath = post.firstImagePath else { continue }

                do {
                    if let imageURL = try await supabaseManager.resolveCommunityPostImageURL(
                        from: imagePath,
                        cacheKey: imagePath
                    ) {
                        postImageURLs[post.id] = imageURL
                    }
                } catch {
                    logger.error(
                        "Community post image URL resolution failed. postID: \(post.id.uuidString, privacy: .public), error: \(String(describing: error), privacy: .private)"
                    )
                }
            }

            return CommunityFeedResult(
                posts: posts,
                likedPostIDs: likedPostIDs,
                authorNicknames: authorNicknames,
                authorProfileImageURLs: authorProfileImageURLs,
                postImageURLs: postImageURLs
            )
        }
        .map {
            .setPosts(
                requestID: requestID,
                isFirstPage: cursor == nil,
                posts: $0.posts,
                likedPostIDs: $0.likedPostIDs,
                authorNicknames: $0.authorNicknames,
                authorProfileImageURLs: $0.authorProfileImageURLs,
                postImageURLs: $0.postImageURLs
            )
        }
        .asObservable()
        .catch { error in
            let message = (error as? AuthError)?.userMessage
                ?? "게시글을 불러오지 못했어요. 잠시 후 다시 시도해주세요."
            return .just(.pageFailed(requestID, message))
        }
    }

    private func refreshUnreadNotificationState() -> Observable<Mutation> {
        let requestID = UUID()
        return Single<Bool>.create { [notificationDBManager] in
            try await notificationDBManager.hasUnreadNotifications()
        }
        .map { Mutation.finishUnreadCheck(requestID, $0) }
        .asObservable()
        .catchAndReturn(.finishUnreadCheck(requestID, nil))
        .startWith(.beginUnreadCheck(requestID))
    }
}

nonisolated private struct CommunityFeedResult: Sendable {
    let posts: [CommunityPost]
    let likedPostIDs: Set<UUID>
    let authorNicknames: [UUID: String]
    let authorProfileImageURLs: [UUID: URL]
    let postImageURLs: [UUID: URL]
}
