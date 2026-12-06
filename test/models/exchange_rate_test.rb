require "test_helper"
require "ostruct"

class ExchangeRateTest < ActiveSupport::TestCase
  include ProviderTestHelper

  setup do
    @provider = mock

    ExchangeRate.stubs(:provider).returns(@provider)
  end

  test "finds rate in DB" do
    existing_rate = exchange_rates(:one)

    @provider.expects(:fetch_exchange_rate).never

    assert_equal existing_rate, ExchangeRate.find_or_fetch_rate(
                                              from: existing_rate.from_currency,
                                              to: existing_rate.to_currency,
                                              date: existing_rate.date
                                            )
  end

  test "fetches rate from provider without cache" do
    ExchangeRate.delete_all

    provider_response = provider_success_response(
      OpenStruct.new(
        from: "USD",
        to: "EUR",
        date: Date.current,
        rate: 1.2
      )
    )

    @provider.expects(:fetch_exchange_rate).returns(provider_response)

    assert_no_difference "ExchangeRate.count" do
      assert_equal 1.2, ExchangeRate.find_or_fetch_rate(from: "USD", to: "EUR", date: Date.current, cache: false).rate
    end
  end

  test "fetches rate from provider with cache" do
    ExchangeRate.delete_all

    provider_response = provider_success_response(
      OpenStruct.new(
        from: "USD",
        to: "EUR",
        date: Date.current,
        rate: 1.2
      )
    )

    @provider.expects(:fetch_exchange_rate).returns(provider_response)

    assert_difference "ExchangeRate.count", 1 do
      assert_equal 1.2, ExchangeRate.find_or_fetch_rate(from: "USD", to: "EUR", date: Date.current, cache: true).rate
    end
  end

  test "returns nil on provider error" do
    provider_response = provider_error_response(StandardError.new("Test error"))

    @provider.expects(:fetch_exchange_rate).returns(provider_response)

    assert_nil ExchangeRate.find_or_fetch_rate(from: "USD", to: "EUR", date: Date.current, cache: true)
  end

  test "reuses nearest cached rate within lookback window instead of calling provider" do
    # Simulate a rate saved under Friday's date when Saturday is requested
    friday = 1.day.ago.to_date
    ExchangeRate.create!(from_currency: "USD", to_currency: "JPY", date: friday, rate: 150.5)

    saturday = Date.current

    @provider.expects(:fetch_exchange_rate).never

    result = ExchangeRate.find_or_fetch_rate(from: "USD", to: "JPY", date: saturday)
    assert_equal 150.5, result.rate
    assert_equal friday, result.date
  end

  test "does not reuse cached rate outside lookback window" do
    old_date = (ExchangeRate::NEAREST_RATE_LOOKBACK_DAYS + 1).days.ago.to_date
    ExchangeRate.create!(from_currency: "USD", to_currency: "JPY", date: old_date, rate: 140.0)

    provider_response = provider_success_response(
      OpenStruct.new(from: "USD", to: "JPY", date: Date.current, rate: 155.0)
    )

    @provider.expects(:fetch_exchange_rate).returns(provider_response)

    result = ExchangeRate.find_or_fetch_rate(from: "USD", to: "JPY", date: Date.current)
    assert_equal 155.0, result.rate
  end

  test "reuses inverse cached rate within lookback window instead of calling provider" do
    yesterday = 1.day.ago.to_date
    ExchangeRate.create!(from_currency: "PYG", to_currency: "USD", date: yesterday, rate: BigDecimal("0.00015625"))

    @provider.expects(:fetch_exchange_rate).never

    result = ExchangeRate.find_or_fetch_rate(from: "USD", to: "PYG", date: Date.current)
    assert_not_nil result
    assert_in_delta 6400.0, result.rate.to_f, 0.01
    assert_equal yesterday, result.date
  end

  test "falls back to latest stored rate outside lookback window when provider fails" do
    old_date = (ExchangeRate::NEAREST_RATE_LOOKBACK_DAYS + 5).days.ago.to_date
    ExchangeRate.create!(from_currency: "USD", to_currency: "PYG", date: old_date, rate: 6350.0)

    provider_response = provider_error_response(StandardError.new("Provider down"))
    @provider.expects(:fetch_exchange_rate).returns(provider_response)

    rates = ExchangeRate.rates_for([ "USD" ], to: "PYG", date: Date.current)
    assert_equal 6350.0, rates["USD"].to_f
  end

  test "falls back to latest inverse stored rate outside lookback window when provider fails" do
    old_date = (ExchangeRate::NEAREST_RATE_LOOKBACK_DAYS + 5).days.ago.to_date
    ExchangeRate.create!(from_currency: "PYG", to_currency: "USD", date: old_date, rate: BigDecimal("0.00015625"))

    provider_response = provider_error_response(StandardError.new("Provider down"))
    @provider.expects(:fetch_exchange_rate).returns(provider_response)

    rates = ExchangeRate.rates_for([ "USD" ], to: "PYG", date: Date.current)
    assert_in_delta 6400.0, rates["USD"].to_f, 0.01
  end

  test "uses fallback provider when primary provider fails" do
    ExchangeRate.delete_all

    fallback_provider = mock
    ExchangeRate.stubs(:fallback_providers_for).with(@provider).returns([ fallback_provider ])

    @provider.expects(:fetch_exchange_rate).returns(provider_error_response(StandardError.new("Primary down")))
    fallback_provider.expects(:fetch_exchange_rate).returns(
      provider_success_response(OpenStruct.new(from: "USD", to: "PYG", date: Date.current, rate: 6300.0))
    )

    result = ExchangeRate.find_or_fetch_rate(from: "USD", to: "PYG", date: Date.current, cache: true)
    assert_equal 6300.0, result.rate
    assert_equal 6300.0, ExchangeRate.find_by!(from_currency: "USD", to_currency: "PYG", date: Date.current).rate
  end
end
