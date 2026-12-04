//
//  AuthViewModel.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation
import Observation

/// The sign-in / sign-up screen's state (Phase 7A, ported from DevJourney iOS).
/// Android analogy: AuthViewModel with a StateFlow of the form.
@MainActor
@Observable
final class AuthViewModel {
    var isRegisterMode = false
    var name = "" { didSet { nameError = nil; errorMessage = nil } }
    var email = "" { didSet { emailError = nil; errorMessage = nil } }
    var password = "" { didSet { passwordError = nil; errorMessage = nil } }

    private(set) var nameError: String?
    private(set) var emailError: String?
    private(set) var passwordError: String?
    /// From the server, e.g. "Incorrect email or password."
    private(set) var errorMessage: String?
    private(set) var isSubmitting = false

    static let minPasswordLength = 8 // the API's rule

    private let authRepository: any AuthRepository

    init(authRepository: any AuthRepository) {
        self.authRepository = authRepository
    }

    func toggleMode() {
        isRegisterMode.toggle()
        name = ""
        password = ""
        nameError = nil
        emailError = nil
        passwordError = nil
        errorMessage = nil
    }

    /// Quick checks for instant feedback. The SERVER still validates
    /// everything; these only save a round trip for obvious mistakes.
    func validate() -> Bool {
        nameError = isRegisterMode && name.trimmingCharacters(in: .whitespaces).isEmpty ? "Enter your name" : nil
        emailError = email.contains("@") ? nil : "Enter a valid email"
        if password.isEmpty {
            passwordError = "Enter your password"
        } else if isRegisterMode && password.count < Self.minPasswordLength {
            passwordError = "Use at least \(Self.minPasswordLength) characters"
        } else {
            passwordError = nil
        }
        return nameError == nil && emailError == nil && passwordError == nil
    }

    func submit() async {
        guard !isSubmitting, validate() else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            if isRegisterMode {
                try await authRepository.register(name: name, email: email, password: password)
            } else {
                try await authRepository.login(email: email, password: password)
            }
            // Signed in: RootView swaps this screen for the app, and
            // RoamReadyApp's `.task(id:)` starts the first sync.
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? error.localizedDescription
        }
    }
}
