# frozen_string_literal: true

class BankCatalog
  NETWORKS = %w[visa mastercard amex cabal dinelco diners discover other].freeze

  NETWORK_META = {
    "visa" => { code: "visa", label: "Visa" },
    "mastercard" => { code: "mastercard", label: "Mastercard" },
    "takenos" => {
      code: "takenos",
      name: "Takenos",
      short_name: "Takenos",
      country: "INTL",
      color: "#6D28D9",
      gradient: "linear-gradient(135deg, #6D28D9 0%, #4C1D95 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/takenos.png",
      card_issuer: true,
      domains: %w[takenos.com],
      aliases: [ "takenos" ]
    },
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
    # Paraguay — Bancos, Financieras, Casas de Bolsa y Billeteras
    "itau_py" => {
      code: "itau_py",
      name: "Itaú Paraguay",
      short_name: "Itaú",
      country: "PY",
      color: "#EC7000",
      gradient: "linear-gradient(135deg, #EC7000 0%, #A34700 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/itau_py.svg",
      card_issuer: true,
      domains: %w[itau.com.py itau.com.br itau.com],
      aliases: [ "itau paraguay", "banco itau", "itau" ]
    },
    "sudameris" => {
      code: "sudameris",
      name: "Sudameris Bank",
      short_name: "Sudameris",
      country: "PY",
      color: "#D90429",
      gradient: "linear-gradient(135deg, #D90429 0%, #7F091A 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/sudameris.png",
      card_issuer: true,
      domains: %w[sudameris.com.py],
      aliases: [ "sudameris bank", "banco sudameris", "sudameris" ]
    },
    "ueno" => {
      code: "ueno",
      name: "ueno bank",
      short_name: "ueno",
      country: "PY",
      color: "#00D67D",
      gradient: "linear-gradient(135deg, #00C16E 0%, #047857 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/ueno.svg",
      card_issuer: true,
      domains: %w[ueno.com.py uenobank.com.py],
      aliases: [ "ueno bank", "banco ueno", "ueno" ]
    },
    "bnf" => {
      code: "bnf",
      name: "Banco Nacional de Fomento",
      short_name: "BNF",
      country: "PY",
      color: "#004B87",
      gradient: "linear-gradient(135deg, #004B87 0%, #00284D 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/bnf.png",
      card_issuer: true,
      domains: %w[bnf.gov.py],
      aliases: [ "banco nacional de fomento", "bnf" ]
    },
    "interfisa" => {
      code: "interfisa",
      name: "Interfisa Banco",
      short_name: "Interfisa",
      country: "PY",
      color: "#007A3E",
      gradient: "linear-gradient(135deg, #007A3E 0%, #004422 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/interfisa.png",
      card_issuer: true,
      domains: %w[interfisa.com.py],
      aliases: [ "interfisa banco", "banco interfisa", "interfisa" ]
    },
    "continental" => {
      code: "continental",
      name: "Banco Continental",
      short_name: "Continental",
      country: "PY",
      color: "#0033A0",
      gradient: "linear-gradient(135deg, #0033A0 0%, #001A57 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/continental.png",
      card_issuer: true,
      domains: %w[bancontinental.com.py continental.com.py],
      aliases: [ "banco continental", "bancontinental", "continental" ]
    },
    "familiar" => {
      code: "familiar",
      name: "Banco Familiar",
      short_name: "Familiar",
      country: "PY",
      color: "#E63946",
      gradient: "linear-gradient(135deg, #E63946 0%, #9E1B24 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/familiar.png",
      card_issuer: true,
      domains: %w[familiar.com.py],
      aliases: [ "banco familiar", "familiar" ]
    },
    "gnb" => {
      code: "gnb",
      name: "Banco GNB Paraguay",
      short_name: "GNB",
      country: "PY",
      color: "#005EB8",
      gradient: "linear-gradient(135deg, #005EB8 0%, #00356B 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/gnb.png",
      card_issuer: true,
      domains: %w[bancognb.com.py gnb.com.py],
      aliases: [ "banco gnb paraguay", "banco gnb", "gnb paraguay", "gnb" ]
    },
    "basa_capital" => {
      code: "basa_capital",
      name: "Basa Capital",
      short_name: "Basa Capital",
      country: "PY",
      color: "#0077C8",
      gradient: "linear-gradient(135deg, #0077C8 0%, #004E8A 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/basa_capital.png",
      card_issuer: false,
      domains: %w[basacapital.com.py],
      aliases: [ "basa capital", "basacapital" ]
    },
    "basa" => {
      code: "basa",
      name: "Banco Basa",
      short_name: "Basa",
      country: "PY",
      color: "#1E3A8A",
      gradient: "linear-gradient(135deg, #1E3A8A 0%, #111F4D 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/basa.svg",
      card_issuer: true,
      domains: %w[bancobasa.com.py basa.com.py],
      aliases: [ "banco basa", "basa" ]
    },
    "atlas" => {
      code: "atlas",
      name: "Banco Atlas",
      short_name: "Atlas",
      country: "PY",
      color: "#0F766E",
      gradient: "linear-gradient(135deg, #0F766E 0%, #0B4A45 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/atlas.png",
      card_issuer: true,
      domains: %w[bancoatlas.com.py atlas.com.py],
      aliases: [ "banco atlas", "atlas" ]
    },
    "coomecipar" => {
      code: "coomecipar",
      name: "Coomecipar",
      short_name: "Coomecipar",
      country: "PY",
      color: "#16A34A",
      gradient: "linear-gradient(135deg, #16A34A 0%, #14532D 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/coomecipar.png",
      card_issuer: true,
      domains: %w[coomecipar.coop.py],
      aliases: [ "cooperativa coomecipar", "coomecipar" ]
    },
    "bancop" => {
      code: "bancop",
      name: "Bancop",
      short_name: "Bancop",
      country: "PY",
      color: "#15803D",
      gradient: "linear-gradient(135deg, #15803D 0%, #073B1C 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/bancop.png",
      card_issuer: true,
      domains: %w[bancop.com.py],
      aliases: [ "bancop" ]
    },
    "mango" => {
      code: "mango",
      name: "Mango",
      short_name: "Mango",
      country: "PY",
      color: "#6D28D9",
      gradient: "linear-gradient(135deg, #6D28D9 0%, #4C1D95 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/mango.png",
      card_issuer: false,
      domains: %w[mango.com.py],
      aliases: [ "billetera mango", "mango" ]
    },
    "eko" => {
      code: "eko",
      name: "Eko",
      short_name: "Eko",
      country: "PY",
      color: "#0284C7",
      gradient: "linear-gradient(135deg, #0284C7 0%, #0369A1 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/eko.png",
      card_issuer: true,
      domains: %w[eko.com.py],
      aliases: [ "tarjeta eko", "cuenta eko", "eko" ]
    },
    "vision" => {
      code: "vision",
      name: "Visión Banco",
      short_name: "Visión",
      country: "PY",
      color: "#0055A5",
      gradient: "linear-gradient(135deg, #0055A5 0%, #003366 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/vision.svg",
      card_issuer: true,
      domains: %w[visionbanco.com],
      aliases: [ "vision banco", "banco vision", "vision" ]
    },
    "solar" => {
      code: "solar",
      name: "Solar Banco",
      short_name: "Solar",
      country: "PY",
      color: "#EA580C",
      gradient: "linear-gradient(135deg, #EA580C 0%, #9A3412 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/solar.png",
      card_issuer: true,
      domains: %w[solar.com.py],
      aliases: [ "solar banco", "banco solar", "solar" ]
    },
    "rio" => {
      code: "rio",
      name: "Banco Río",
      short_name: "Banco Río",
      country: "PY",
      color: "#1D4ED8",
      gradient: "linear-gradient(135deg, #1D4ED8 0%, #1E3A8A 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/rio.svg",
      card_issuer: true,
      domains: %w[bancorio.com.py],
      aliases: [ "banco rio", "bco rio" ]
    },
    "tigo_money" => {
      code: "tigo_money",
      name: "Tigo Money",
      short_name: "Tigo Money",
      country: "PY",
      color: "#00377B",
      gradient: "linear-gradient(135deg, #00377B 0%, #001F47 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/tigo_money.png",
      card_issuer: false,
      domains: %w[tigomoney.com.py tigo.com.py],
      aliases: [ "tigo money", "tigomoney" ]
    },
    "personal_pay" => {
      code: "personal_pay",
      name: "Personal Pay",
      short_name: "Personal Pay",
      country: "PY",
      color: "#009FE3",
      gradient: "linear-gradient(135deg, #009FE3 0%, #006B9E 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/personal_pay.png",
      card_issuer: false,
      domains: %w[personalpay.com.py personal.com.py],
      aliases: [ "personal pay", "billetera personal" ]
    },
    "zimple" => {
      code: "zimple",
      name: "Zimple",
      short_name: "Zimple",
      country: "PY",
      color: "#00A859",
      gradient: "linear-gradient(135deg, #00A859 0%, #006B38 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/zimple.png",
      card_issuer: false,
      domains: %w[zimple.com.py],
      aliases: [ "zimple" ]
    },
    "cadiem" => {
      code: "cadiem",
      name: "CADIEM",
      short_name: "CADIEM",
      country: "PY",
      color: "#0F3D6E",
      gradient: "linear-gradient(135deg, #0F3D6E 0%, #082340 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/cadiem.png",
      card_issuer: false,
      domains: %w[cadiem.com.py],
      aliases: [ "cadiem", "fondo mutuo cadiem" ]
    },
    "investor" => {
      code: "investor",
      name: "Investor Casa de Bolsa",
      short_name: "Investor",
      country: "PY",
      color: "#0F172A",
      gradient: "linear-gradient(135deg, #0F172A 0%, #1E293B 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/investor.png",
      card_issuer: false,
      domains: %w[investor.com.py],
      aliases: [ "investor casa de bolsa", "investor" ]
    },

    # International
    "takenos" => {
      code: "takenos",
      name: "Takenos",
      short_name: "Takenos",
      country: "INTL",
      color: "#6D28D9",
      gradient: "linear-gradient(135deg, #6D28D9 0%, #4C1D95 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/takenos.png",
      card_issuer: true,
      domains: %w[takenos.com],
      aliases: [ "takenos" ]
    },
    "amex" => {
      code: "amex",
      name: "American Express",
      short_name: "Amex",
      country: "INTL",
      color: "#006FCF",
      gradient: "linear-gradient(135deg, #006FCF 0%, #003D75 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/amex.png",
      card_issuer: true,
      domains: %w[americanexpress.com amex.com],
      aliases: [ "american express", "amex" ]
    },
    "chase" => {
      code: "chase",
      name: "Chase",
      short_name: "Chase",
      country: "INTL",
      color: "#117ACA",
      gradient: "linear-gradient(135deg, #117ACA 0%, #0A4B80 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/chase.png",
      card_issuer: true,
      domains: %w[chase.com],
      aliases: [ "jpmorgan chase", "chase" ]
    },
    "bofa" => {
      code: "bofa",
      name: "Bank of America",
      short_name: "BofA",
      country: "INTL",
      color: "#E31837",
      gradient: "linear-gradient(135deg, #E31837 0%, #8C0D20 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/bofa.png",
      card_issuer: true,
      domains: %w[bankofamerica.com],
      aliases: [ "bank of america", "bofa" ]
    },
    "citi" => {
      code: "citi",
      name: "Citibank",
      short_name: "Citi",
      country: "INTL",
      color: "#003B70",
      gradient: "linear-gradient(135deg, #003B70 0%, #001C38 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/citi.png",
      card_issuer: true,
      domains: %w[citi.com citibank.com],
      aliases: [ "citibank", "citi" ]
    },
    "mercury" => {
      code: "mercury",
      name: "Mercury",
      short_name: "Mercury",
      country: "INTL",
      color: "#5856D6",
      gradient: "linear-gradient(135deg, #5856D6 0%, #2B297A 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/mercury.svg",
      card_issuer: true,
      domains: %w[mercury.com],
      aliases: [ "mercury" ]
    },
    "wise" => {
      code: "wise",
      name: "Wise",
      short_name: "Wise",
      country: "INTL",
      color: "#163300",
      gradient: "linear-gradient(135deg, #163300 0%, #2C5E00 100%)",
      text_color: "#9FE870",
      logo_asset: "banks/wise.png",
      card_issuer: true,
      domains: %w[wise.com transferwise.com],
      aliases: [ "transferwise", "wise" ]
    },
    "binance" => {
      code: "binance",
      name: "Binance",
      short_name: "Binance",
      country: "INTL",
      color: "#F0B90B",
      gradient: "linear-gradient(135deg, #181A20 0%, #2B3139 100%)",
      text_color: "#F0B90B",
      logo_asset: "banks/binance.png",
      card_issuer: false,
      domains: %w[binance.com],
      aliases: [ "binance" ]
    },
    "custom" => {
      code: "custom",
      name: "Otra entidad",
      short_name: "Otra",
      country: "INTL",
      color: "#334155",
      gradient: "linear-gradient(135deg, #334155 0%, #0F172A 100%)",
      text_color: "#FFFFFF",
      logo_asset: "banks/custom.svg",
      card_issuer: true,
      domains: [],
      aliases: []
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
      ISSUERS.values
             .select { |issuer| issuer[:card_issuer] != false }
             .map { |issuer| [ issuer[:name], issuer[:code] ] }
    end

    def all_options_for_select
      ISSUERS.values.map { |issuer| [ issuer[:name], issuer[:code] ] }
    end

    def institution_names_for_datalist
      ISSUERS.values
             .reject { |issuer| issuer[:code] == "custom" }
             .map { |issuer| issuer[:name] }
    end

    # Resolves the best matching BankCatalog entry for an account based on
    # explicit issuer_code, institution_domain, institution_name, or account name.
    # Returns nil when no known financial entity matches (so generic accounts fall
    # back cleanly to a monogram/color badge).
    def match(issuer_code: nil, institution_domain: nil, institution_name: nil, name: nil)
      if issuer_code.present?
        code = issuer_code.to_s.strip.downcase
        if code != "custom"
          found = find(code)
          return found if found
        end
      end

      if institution_domain.present?
        found = match_by_domain(institution_domain)
        return found if found
      end

      [ institution_name, name ].each do |candidate|
        next if candidate.blank?

        found = match_by_text(candidate)
        return found if found
      end

      nil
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

    private

      def match_by_domain(raw_domain)
        normalized = raw_domain.to_s.strip.downcase
                               .sub(%r{\Ahttps?://}, "")
                               .sub(/\Awww\./, "")
                               .split("/").first.to_s
        return nil if normalized.blank?

        searchable_entries.find do |entry|
          Array(entry[:domains]).any? do |domain|
            normalized == domain || normalized.end_with?(".#{domain}")
          end
        end
      end

      def match_by_text(raw_text)
        normalized = normalize_text(raw_text)
        return nil if normalized.blank?

        alias_pairs.each do |alias_str, entry|
          return entry if normalized.match?(/(?:^|\b)#{Regexp.escape(alias_str)}(?:\b|$)/)
        end

        nil
      end

      def normalize_text(value)
        ActiveSupport::Inflector.transliterate(value.to_s)
                                .downcase
                                .gsub(/[^a-z0-9]+/, " ")
                                .strip
      end

      def searchable_entries
        @searchable_entries ||= ISSUERS.values.reject { |entry| entry[:code] == "custom" }
      end

      def alias_pairs
        @alias_pairs ||= begin
          pairs = []
          searchable_entries.each do |entry|
            candidates = Array(entry[:aliases]) + [ entry[:name], entry[:short_name] ]
            candidates.uniq.each do |candidate|
              norm = normalize_text(candidate)
              pairs << [ norm, entry ] if norm.present?
            end
          end
          # Match longest/most specific phrases first (e.g. "basa capital" before "basa").
          pairs.sort_by { |norm, _| -norm.length }
        end
      end
  end
end
