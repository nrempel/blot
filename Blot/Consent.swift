import SwiftUI

extension Conversation {
    var resumeMessage: String {
        #if DEBUG
            if store.testServerMode {
                return "The next request goes to the test server. Nothing will be sent now."
            }
        #endif
        if ineligible {
            return
                "Choose another account or workspace. If your eligibility changed, choose Check access to reload the model list. Your previous request won’t be repeated."
        }
        return checkingAccess
            ? "Check access reloads the model list. If that fails, sign in again with the same ChatGPT account to renew plan access and check its models. Neither action sends a message."
            : "No messages will be sent now. Your next request will use your ChatGPT plan and may still be limited."
    }

    func connect() {
        focused = false
        #if DEBUG
            if store.testServerMode {
                Task { await store.loadAccount() }
                return
            }
        #endif
        consent = true
    }

    func signIn() {
        guard !store.testServerMode else { return }
        focused = false
        guard store.save() else { return }
        #if targetEnvironment(simulator)
            let checkCancellation = store.cancellationCheck()
        #endif
        login.start(store.account) { result in
            switch result {
            case .success:
                Task { await store.loadAccount(afterSignIn: true) }
            case .failure(let error):
                if error is CancellationError {
                    #if targetEnvironment(simulator)
                        checkCancellation()
                    #endif
                } else {
                    let problem = error as? Problem
                    store.issue = problem?.message ?? "Sign-in failed. Try again."
                    if problem?.recovery == .consent {
                        Task { await store.loadAccount() }
                    }
                }
            }
        }
    }
}
