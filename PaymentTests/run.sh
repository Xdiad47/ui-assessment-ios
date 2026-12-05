#!/bin/sh
# Runs the payment tests on the Mac. No Simulator, no device, no network and no real payment.
# The folder sits outside the app's "Itzeazy" folder, so nothing here is built into the app.
set -e
cd "$(dirname "$0")/.."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
P=Itzeazy/Payments
xcrun --sdk macosx swiftc -parse-as-library -swift-version 5 -default-isolation MainActor -D DEBUG \
  -enable-upcoming-feature NonisolatedNonsendingByDefault \
  -enable-upcoming-feature InferIsolatedConformances \
  -enable-upcoming-feature MemberImportVisibility \
  Itzeazy/Models/OrdersAPIModels.swift Itzeazy/Models/BookingDetailRows.swift \
  Itzeazy/Models/DummyTicketRules.swift Itzeazy/Models/AttestationRules.swift Itzeazy/Models/BookingService.swift \
  Itzeazy/Models/AddressModels.swift Itzeazy/Models/OrderStepRules.swift \
  Itzeazy/Views/Components/OrderPaymentSection.swift \
  $P/PaymentModels.swift $P/PaymentURLPolicy.swift $P/PaymentsService.swift \
  $P/PendingPaymentStore.swift $P/PaymentColumnRules.swift $P/PaymentFlowController.swift \
  PaymentTests/PaymentTests.swift PaymentTests/BookingTests.swift -o "$OUT/payment-tests"
"$OUT/payment-tests"
