# frozen_string_literal: true

require "test_helper"

class Provider::Openai::TextTransactionsExtractorTest < ActiveSupport::TestCase
  class FakeClient
    attr_reader :last_parameters

    def initialize(response_content)
      @response_content = response_content
    end

    def chat(parameters:)
      @last_parameters = parameters
      {
        "choices" => [
          {
            "message" => {
              "content" => @response_content
            }
          }
        ]
      }
    end
  end

  test "extracts multiple PYG movements normalizing mil, k, and dot thousands" do
    json = {
      items: [
        {
          name: "Almuerzo",
          merchant: "Almuerzo",
          amount: "25 mil",
          currency: "Gs.",
          date: "2026-12-07",
          direction: "expense",
          category_name: "Restaurantes"
        },
        {
          name: "Uber",
          merchant: "Uber",
          amount: "12k",
          currency: "PYG",
          date: "2026-12-07",
          direction: "expense",
          category_name: "Transporte"
        },
        {
          name: "Superseis",
          merchant: "Superseis",
          amount: "185.000",
          currency: "PYG",
          date: "2026-12-07",
          direction: "expense",
          category_name: "Supermercado"
        }
      ]
    }.to_json

    extractor = Provider::Openai::TextTransactionsExtractor.new(
      client: FakeClient.new(json),
      text: "Almuerzo 25 mil + Uber 12k + Superseis 185.000",
      model: "gpt-4.1",
      default_currency: "PYG",
      categories: [ { name: "Restaurantes" }, { name: "Transporte" }, { name: "Supermercado" } ],
      today: Date.new(2026, 12, 7)
    )

    result = extractor.extract
    assert_equal 3, result[:items].size

    first, second, third = result[:items]
    assert_equal "Almuerzo", first[:name]
    assert_equal 25_000.0, first[:amount]
    assert_equal "PYG", first[:currency]
    assert_equal "Restaurantes", first[:category_name]

    assert_equal "Uber", second[:name]
    assert_equal 12_000.0, second[:amount]
    assert_equal "PYG", second[:currency]

    assert_equal "Superseis", third[:name]
    assert_equal 185_000.0, third[:amount]
  end

  test "preserves USD decimals and income direction" do
    json = {
      items: [
        {
          name: "Cobro freelance",
          amount: "125.50",
          currency: "USD",
          date: "2026-12-06",
          direction: "income",
          category_name: nil
        }
      ]
    }.to_json

    extractor = Provider::Openai::TextTransactionsExtractor.new(
      client: FakeClient.new(json),
      text: "Cobro freelance USD 125.50",
      model: "gpt-4.1",
      default_currency: "PYG",
      today: Date.new(2026, 12, 7)
    )

    result = extractor.extract
    assert_equal 1, result[:items].size
    assert_equal "USD", result[:items].first[:currency]
    assert_equal 125.5, result[:items].first[:amount]
    assert_equal "income", result[:items].first[:direction]
  end
end
