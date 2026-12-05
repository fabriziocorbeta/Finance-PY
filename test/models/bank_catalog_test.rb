# frozen_string_literal: true

require "test_helper"

class BankCatalogTest < ActiveSupport::TestCase
  test "exposes paraguay and international issuers" do
    paraguay_codes = BankCatalog.paraguay.map { |i| i[:code] }
    intl_codes = BankCatalog.international.map { |i| i[:code] }

    assert_includes paraguay_codes, "itau_py"
    assert_includes paraguay_codes, "sudameris"
    assert_includes paraguay_codes, "ueno"
    assert_includes paraguay_codes, "bnf"
    assert_includes paraguay_codes, "continental"
    assert_includes paraguay_codes, "familiar"
    assert_includes paraguay_codes, "gnb"
    assert_includes paraguay_codes, "basa"
    assert_includes paraguay_codes, "atlas"
    assert_includes paraguay_codes, "coomecipar"
    assert_includes paraguay_codes, "bancop"
    assert_includes paraguay_codes, "basa_capital"
    assert_includes paraguay_codes, "mango"
    assert_includes paraguay_codes, "eko"
    assert_includes paraguay_codes, "vision"
    assert_includes paraguay_codes, "solar"
    assert_includes paraguay_codes, "rio"
    assert_includes paraguay_codes, "tigo_money"
    assert_includes paraguay_codes, "personal_pay"
    assert_includes paraguay_codes, "zimple"
    assert_includes paraguay_codes, "cadiem"
    assert_includes paraguay_codes, "investor"

    assert_includes intl_codes, "takenos"
    assert_includes intl_codes, "amex"
    assert_includes intl_codes, "chase"
    assert_includes intl_codes, "binance"
    assert_includes intl_codes, "custom"
    assert_equal BankCatalog.all.size, BankCatalog.paraguay.size + BankCatalog.international.size
  end

  test "every catalog entry references an existing svg or png asset" do
    BankCatalog.all.each do |entry|
      asset_path = Rails.root.join("app/assets/images", entry[:logo_asset])
      assert File.exist?(asset_path), "Expected #{entry[:logo_asset]} to exist for #{entry[:code]}"
    end
  end

  test "match resolves entity by issuer_code, domain, institution_name, or account name" do
    assert_equal "itau_py", BankCatalog.match(issuer_code: "itau_py", name: "Cuenta")[:code]
    assert_equal "itau_py", BankCatalog.match(issuer_code: "custom", name: "Tarjeta ITAÚ")[:code]
    assert_equal "continental", BankCatalog.match(institution_domain: "https://www.bancontinental.com.py/empresas")[:code]
    assert_equal "basa_capital", BankCatalog.match(name: "Basa Capital")[:code]
    assert_equal "basa", BankCatalog.match(name: "Banco Basa")[:code]
    assert_equal "ueno", BankCatalog.match(institution_name: "ueno bank")[:code]
    assert_equal "mango", BankCatalog.match(name: "Mango")[:code]
    assert_equal "takenos", BankCatalog.match(name: "Takenos")[:code]
    assert_equal "rio", BankCatalog.match(institution_name: "Banco Río")[:code]

    assert_nil BankCatalog.match(name: "Salario Mensual")
    assert_nil BankCatalog.match(name: "Activos - Relojes")
  end

  test "find normalizes code case and whitespace" do
    itau = BankCatalog.find("  ITAU_PY ")
    assert_not_nil itau
    assert_equal "Itaú Paraguay", itau[:name]
    assert_equal "Itaú", itau[:short_name]
    assert_equal "PY", itau[:country]

    assert_nil BankCatalog.find(nil)
    assert_nil BankCatalog.find("")
    assert_nil BankCatalog.find("unknown_bank")
  end

  test "meta_for falls back to custom issuer for unknown code" do
    custom = BankCatalog.meta_for("nonexistent_bank")
    assert_equal "custom", custom[:code]
    assert_equal "Otra entidad", custom[:name]
  end

  test "theme_gradient returns theme gradient or falls back to issuer gradient" do
    itau_gradient = BankCatalog.find("itau_py")[:gradient]
    obsidian_gradient = BankCatalog::THEME_META["obsidian"][:gradient]

    assert_equal obsidian_gradient, BankCatalog.theme_gradient("obsidian", issuer_code: "itau_py")
    assert_equal itau_gradient, BankCatalog.theme_gradient("issuer", issuer_code: "itau_py")
    assert_equal itau_gradient, BankCatalog.theme_gradient("issuer_default", issuer_code: "itau_py")
    assert_equal itau_gradient, BankCatalog.theme_gradient(nil, issuer_code: "itau_py")
    assert_equal itau_gradient, BankCatalog.theme_gradient("unknown_theme", issuer_code: "itau_py")
  end

  test "network_label and select options return expected pairs" do
    assert_equal "Visa", BankCatalog.network_label("visa")
    assert_equal "Cabal", BankCatalog.network_label("cabal")
    assert_equal "Dinelco", BankCatalog.network_label("dinelco")
    assert_equal "Custom Net", BankCatalog.network_label("custom_net")

    issuer_options = BankCatalog.options_for_select
    assert_includes issuer_options, [ "Itaú Paraguay", "itau_py" ]

    network_options = BankCatalog.network_options_for_select
    assert_includes network_options, [ "Mastercard", "mastercard" ]

    theme_options = BankCatalog.theme_options_for_select
    assert_includes theme_options, [ "Obsidian Matte", "obsidian" ]
  end
end
