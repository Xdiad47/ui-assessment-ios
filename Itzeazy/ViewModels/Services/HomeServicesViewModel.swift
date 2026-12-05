import Foundation
import Combine

// MARK: - ServiceWebItem
// Describes a single home-screen service button that opens a WebView.

struct ServiceWebItem: Identifiable {
    let id    = UUID()
    let label: String      // display label (matches HomeServicesGridView tuple)
    let icon : String      // asset image name
    let url  : String      // hard-coded URL to open
}

// MARK: - HomeServicesViewModel
// ViewModel for the "Services We Provide" section on HomeView.
// Single source of truth for all service-grid buttons that open a WebView.

final class HomeServicesViewModel: ObservableObject {

    // Passport, Marriage Reg., Birth Cert., and Pan Card moved to native intro + detail
    // screens (see HomeServicesGridView.serviceCell) — no longer routed through this list.
    // IT Returns/Affidavit/POI-FRRO were removed from the Services grid entirely (matching
    // Android's HomeRepository.getServices(), which no longer lists them). Driving Classes is a
    // public browse-only page, so HomeServicesGridView.serviceCell opens it for guests too.
    let webItems: [ServiceWebItem] = [
        ServiceWebItem(
            label: "Driving\nClasses",
            icon:  "steering_wheel",
            url:   "https://itzeazy.in/driving-school/"
        )
    ]
}
