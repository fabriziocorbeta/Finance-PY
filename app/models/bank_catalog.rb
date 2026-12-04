# frozen_string_literal: true

class BankCatalog
  NETWORKS = %w[visa mastercard amex cabal dinelco diners discover other].freeze

  NETWORK_META = {
    "visa" => { code: "visa", label: "Visa" },
    "mastercard" => { code: "mastercard", label: "Mastercard" },
    "amex" => { code: "amex", label: "American Express" },
    "cabal" => { code: "cabal", label: "Cabal" },
    "dinelco" => { code: "dinelco", label: "Dinelco" },
    "diners" => { code: "diners", label: "Diners Club" },
    "discover" => { code: "discover", label: "Discover" },
    "other" => { code: "other", label: "Otra" }
  }.freeze

  THEMES = %w[issuer issuer_default obsidian midnight emerald crimson sapphire amber violet gold platinum slate].freeze

  THEME_META = {
    "issuer" => { code: "issuer", label: "Color del banco", gradient: nil },
    "issuer_default" => { code: "issuer_default", label: "Color del banco emisor", gradient: nil },
    "obsidian" => { code: "obsidian", label: "Obsidian Matte", gradient: "linear-gradient(135deg, #09090B 0%, #18181B 55%, #27272A 100%)" },
    "midnight" => { code: "midnight", label: "Midnight Blue", gradient: "linear-gradient(135deg, #0F172A 0%, #1E1B4B 55%, #1E3A8A 100%)" },
    "emerald" => { code: "emerald", label: "Emerald Dark", gradient: "linear-gradient(135deg, #022C22 0%, #064E3B 55%, #065F46 100%)" },
    "crimson" => { code: "crimson", label: "Crimson Matte", gradient: "linear-gradient(135deg, #2A0810 0%, #7F1D1D 55%, #9F1239 100%)" },
    "sapphire" => { code: "sapphire", label: "Zafiro", gradient: "linear-gradient(135deg, #1D4ED8 0%, #1E3A8A 100%)" },
    "amber" => { code: "amber", label: "Ámbar", gradient: "linear-gradient(135deg, #B45309 0%, #78350F 100%)" },
    "violet" => { code: "violet", label: "Violeta", gradient: "linear-gradient(135deg, #6D28D9 0%, #4C1D95 100%)" },
    "gold" => { code: "gold", label: "Gold Edition", gradient: "linear-gradient(135deg, #271E09 0%, #78350F 55%, #92400E 100%)" },
    "platinum" => { code: "platinum", label: "Platinum", gradient: "linear-gradient(135deg, #1F2937 0%, #374151 55%, #4B5563 100%)" },
    "slate" => { code: "slate", label: "Grafito", gradient: "linear-gradient(135deg, #334155 0%, #0F172A 100%)" }
  }.freeze

  ISSUERS = {
    # Paraguay
    "itau_py" => {
      code: "itau_py",
      name: "Itaú Paraguay",
      short_name: "Itaú",
      country: "PY",
      color: "#EC7000",
      gradient: "linear-gradient(135deg, #EC7000 0%, #A34700 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/itau_py.svg"
    },
    "sudameris" => {
      code: "sudameris",
      name: "Sudameris Bank",
      short_name: "Sudameris",
      country: "PY",
      color: "#D90429",
      gradient: "linear-gradient(135deg, #D90429 0%, #7F091A 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/sudameris.svg"
    },
    "ueno" => {
      code: "ueno",
      name: "ueno bank",
      short_name: "ueno",
      country: "PY",
      color: "#00D67D",
      gradient: "linear-gradient(135deg, #00C16E 0%, #047857 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/ueno.svg"
    },
    "bnf" => {
      code: "bnf",
      name: "Banco Nacional de Fomento",
      short_name: "BNF",
      country: "PY",
      color: "#004B87",
      gradient: "linear-gradient(135deg, #004B87 0%, #00284D 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/bnf.svg"
    },
    "interfisa" => {
      code: "interfisa",
      name: "Interfisa Banco",
      short_name: "Interfisa",
      country: "PY",
      color: "#007A3E",
      gradient: "linear-gradient(135deg, #007A3E 0%, #004422 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/interfisa.svg"
    },
    "continental" => {
      code: "continental",
      name: "Banco Continental",
      short_name: "Continental",
      country: "PY",
      color: "#0033A0",
      gradient: "linear-gradient(135deg, #0033A0 0%, #001A57 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/continental.svg"
    },
    "familiar" => {
      code: "familiar",
      name: "Banco Familiar",
      short_name: "Familiar",
      country: "PY",
      color: "#E63946",
      gradient: "linear-gradient(135deg, #E63946 0%, #9E1B24 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/familiar.svg"
    },
    "gnb" => {
      code: "gnb",
      name: "Banco GNB Paraguay",
      short_name: "GNB",
      country: "PY",
      color: "#005EB8",
      gradient: "linear-gradient(135deg, #005EB8 0%, #00356B 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/gnb.svg"
    },
    "basa" => {
      code: "basa",
      name: "Banco Basa",
      short_name: "Basa",
      country: "PY",
      color: "#1E3A8A",
      gradient: "linear-gradient(135deg, #1E3A8A 0%, #111F4D 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/basa.svg"
    },
    "atlas" => {
      code: "atlas",
      name: "Banco Atlas",
      short_name: "Atlas",
      country: "PY",
      color: "#0F766E",
      gradient: "linear-gradient(135deg, #0F766E 0%, #0B4A45 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/atlas.svg"
    },
    "coomecipar" => {
      code: "coomecipar",
      name: "Coomecipar",
      short_name: "Coomecipar",
      country: "PY",
      color: "#16A34A",
      gradient: "linear-gradient(135deg, #16A34A 0%, #14532D 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/coomecipar.svg"
    },
    "bancop" => {
      code: "bancop",
      name: "Bancop",
      short_name: "Bancop",
      country: "PY",
      color: "#15803D",
      gradient: "linear-gradient(135deg, #15803D 0%, #073B1C 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/bancop.svg"
    },

    # International
    "amex" => {
      code: "amex",
      name: "American Express",
      short_name: "Amex",
      country: "INTL",
      color: "#006FCF",
      gradient: "linear-gradient(135deg, #006FCF 0%, #003D75 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/amex.svg"
    },
    "chase" => {
      code: "chase",
      name: "Chase",
      short_name: "Chase",
      country: "INTL",
      color: "#117ACA",
      gradient: "linear-gradient(135deg, #117ACA 0%, #0A4B80 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/chase.svg"
    },
    "bofa" => {
      code: "bofa",
      name: "Bank of America",
      short_name: "BofA",
      country: "INTL",
      color: "#E31837",
      gradient: "linear-gradient(135deg, #E31837 0%, #8C0D20 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/bofa.svg"
    },
    "citi" => {
      code: "citi",
      name: "Citibank",
      short_name: "Citi",
      country: "INTL",
      color: "#003B70",
      gradient: "linear-gradient(135deg, #003B70 0%, #001C38 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/citi.svg"
    },
    "mercury" => {
      code: "mercury",
      name: "Mercury",
      short_name: "Mercury",
      country: "INTL",
      color: "#5856D6",
      gradient: "linear-gradient(135deg, #5856D6 0%, #2B297A 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/mercury.svg"
    },
    "wise" => {
      code: "wise",
      name: "Wise",
      short_name: "Wise",
      country: "INTL",
      color: "#163300",
      gradient: "linear-gradient(135deg, #163300 0%, #2C5E00 100%)",
      text_color: "#9FE870",
      logo_asset: "banks/wise.svg"
    },
    "custom" => {
      code: "custom",
      name: "Otra entidad",
      short_name: "Otra",
      country: "INTL",
      color: "#334155",
      gradient: "linear-gradient(135deg, #334155 0%, #0F172A 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/custom.svg"
    }
  }.freeze

  class << self
    def all
      ISSUERS.values
    end

    def paraguay
      ISSUERS.values.select { |issuer| issuer[:country] == "PY" }
    end

    def international
      ISSUERS.values.select { |issuer| issuer[:country] != "PY" }
    end

    def issuer_codes
      ISSUERS.keys
    end
    alias_method :codes, :issuer_codes

    def find(code)
      return nil if code.blank?

      ISSUERS[code.to_s.strip.downcase]
    end

    def meta_for(code)
      find(code) || ISSUERS["custom"]
    end

    def options_for_select
      ISSUERS.values.map { |issuer| [ issuer[:name], issuer[:code] ] }
    end

    def network_label(network)
      NETWORK_META.dig(network.to_s, :label) || network.to_s.titleize
    end

    def network_options_for_select
      NETWORK_META.values.map { |net| [ net[:label], net[:code] ] }
    end

    def theme_gradient(theme, issuer_code: nil)
      if theme.present? && !%w[issuer issuer_default].include?(theme.to_s)
        THEME_META.dig(theme.to_s, :gradient) || meta_for(issuer_code)[:gradient]
      else
        meta_for(issuer_code)[:gradient]
      end
    end

    def theme_options_for_select
      THEME_META.values.map { |t| [ t[:label], t[:code] ] }
    end
  end
end
