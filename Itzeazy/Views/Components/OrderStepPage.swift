import SwiftUI
import UIKit

// MARK: - Order step page
// The frame shared by "Upload Documents", "Schedule Pick Up" and "Share Address": the My Orders
// header over a scrolling page, with loading, error and message states. Not drawn in Figma.

struct OrderStepPage<Content: View>: View {
    let title: String
    let isLoading: Bool
    let loadError: String?
    let onRetry: () -> Void
    @Binding var message: String?
    @ViewBuilder let content: () -> Content

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Color(red: 0.961, green: 0.961, blue: 0.969).ignoresSafeArea()

                VStack(spacing: 0) {
                    OrdersFlowHeader(title: title, safeAreaTop: proxy.safeAreaInsets.top) {
                        presentationMode.wrappedValue.dismiss()
                    }

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            if isLoading {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 120)
                            } else if let loadError {
                                errorState(loadError)
                            } else {
                                content()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .padding(.bottom, max(24, tabBarState.height + 16))
                        .frame(maxWidth: 500)
                        .frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .navigationBarHidden(true)
        .dummyToast($message)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            tabBarState.isHidden = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            tabBarState.isHidden = false
        }
        .onDisappear {
            tabBarState.isHidden = false
        }
    }

    private func errorState(_ text: String) -> some View {
        VStack(spacing: 12) {
            Text(text)
                .font(Font.custom("Inter", size: 14))
                .foregroundColor(Color(red: 0.420, green: 0.447, blue: 0.502))
                .multilineTextAlignment(.center)
            Button("Retry", action: onRetry)
                .font(Font.custom("Inter-Bold", size: 13))
                .foregroundColor(.red)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

struct OrderStepButton: View {
    let title: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Font.custom("Inter-Bold", size: 15))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.red.opacity(enabled ? 1 : 0.45))
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
