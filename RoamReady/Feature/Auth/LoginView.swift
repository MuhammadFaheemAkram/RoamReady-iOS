//
//  LoginView.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import SwiftUI

/// Sign in or create an account (Phase 7A). Shown by `RootView` while
/// nobody is signed in. (Android: AuthScreen behind the SessionGate.)
struct LoginView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: AuthViewModel?

    var body: some View {
        Group {
            if let model {
                content(model: model)
            } else {
                LoadingView()
            }
        }
        .task {
            if model == nil {
                model = AuthViewModel(authRepository: environment.authRepository)
            }
        }
    }

    @ViewBuilder
    private func content(model: AuthViewModel) -> some View {
        @Bindable var model = model

        Form {
            Section {
                VStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(Theme.Color.accent)
                    Text("RoamReady")
                        .font(.largeTitle.bold())
                    Text(model.isRegisterMode ? "Create your account" : "Sign in to keep your trips in sync")
                        .foregroundStyle(Theme.Color.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                if model.isRegisterMode {
                    field(error: model.nameError) {
                        TextField("Name", text: $model.name)
                            .textContentType(.name)
                    }
                }
                field(error: model.emailError) {
                    TextField("Email", text: $model.email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                field(error: model.passwordError) {
                    SecureField(
                        model.isRegisterMode ? "Password (at least \(AuthViewModel.minPasswordLength) characters)" : "Password",
                        text: $model.password
                    )
                    .textContentType(model.isRegisterMode ? .newPassword : .password)
                    .onSubmit { Task { await model.submit() } }
                }
            } footer: {
                if let message = model.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.Color.error)
                }
            }

            Section {
                if model.isSubmitting {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Button {
                        Task { await model.submit() }
                    } label: {
                        Text(model.isRegisterMode ? "Create Account" : "Sign In")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Theme.Spacing.sm)
                    }
                    .buttonStyle(.borderedProminent)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }

            #if DEBUG
            if !model.isRegisterMode {
                Section {
                    // Debug builds only: where the demo account comes from. The
                    // password itself is never in the app (it's in the API's .env).
                    Text("Demo account: demo@roamready.app\nPassword: DEMO_USER_PASSWORD in roamready-api/.env")
                        .font(.footnote)
                        .foregroundStyle(Theme.Color.secondaryText)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .listRowBackground(Color.clear)
                }
            }
            #endif

            Section {
                Button(model.isRegisterMode ? "Already have an account? Sign in" : "New here? Create an account") {
                    model.toggleMode()
                }
                .frame(maxWidth: .infinity)
                .disabled(model.isSubmitting)
                .listRowBackground(Color.clear)
            }
        }
        .disabled(model.isSubmitting)
    }

    /// A field with its error underneath.
    private func field(error: String?, @ViewBuilder input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            input()
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Theme.Color.error)
            }
        }
    }
}

#Preview {
    LoginView()
        .environment(AppEnvironment.preview())
}
