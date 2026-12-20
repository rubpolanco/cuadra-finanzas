import Testing
@testable import Cuadra

@Suite struct RegionTests {
    @Test func knownCountriesMapToTheirCurrency() {
        #expect(RegionCatalog.currency(for: "DO") == "DOP")
        #expect(RegionCatalog.currency(for: "US") == "USD")
        #expect(RegionCatalog.currency(for: "ES") == "EUR")
        #expect(RegionCatalog.currency(for: "MX") == "MXN")
        #expect(RegionCatalog.currency(for: "GB") == "GBP")
    }

    @Test func theListIsLargeSortedAndEveryRowHasACurrency() {
        let list = RegionCatalog.entries(language: .english)
        #expect(list.count > 150)
        #expect(list.contains { $0.code == "DO" && $0.currency == "DOP" })
        #expect(list.map(\.name) == list.map(\.name).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
        #expect(list.allSatisfy { $0.code.count == 2 && $0.currency.count == 3 && !$0.name.isEmpty })
    }

    @Test func spanishNamesFollowTheAppLanguage() {
        #expect(RegionCatalog.name(of: "DE", language: .spanish) == "Alemania")
        #expect(RegionCatalog.name(of: "DE", language: .english) == "Germany")
    }

    @Test func deviceRegionIsUsedOnlyWhenItHasACurrency() {
        #expect(RegionCatalog.suggestedCountry(deviceRegion: "CO") == "CO")
        #expect(RegionCatalog.suggestedCountry(deviceRegion: nil) == "US")
        #expect(RegionCatalog.suggestedCountry(deviceRegion: "ZZ") == "US")
    }

    @Test func flagsComeFromTheCountryCode() {
        #expect(RegionCatalog.flag("DO") == "\u{1F1E9}\u{1F1F4}")
        #expect(RegionCatalog.flag("us") == "\u{1F1FA}\u{1F1F8}")
    }

    @Test func localeCombinesLanguageAndCountry() {
        #expect(AppLocale.locale(language: .spanish, country: "MX").identifier == "es_MX")
        #expect(AppLocale.locale(language: .english, country: "DO").identifier == "en_DO")
    }

    @Test func everyCurrencyHasAReadableName() {
        for code in ["USD", "DOP", "JPY", "CLP"] { #expect(CurrencyInfo.name(code) != code) }
        #expect(CurrencyInfo.all(including: "USD").contains { $0.code == "USD" })
    }
}
