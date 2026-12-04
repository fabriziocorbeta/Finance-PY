# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 iOS Shortcuts', type: :request do
  let(:family) do
    Family.create!(
      name: 'API Family',
      currency: 'PYG',
      locale: 'es',
      date_format: '%d/%m/%Y'
    )
  end

  let(:user) do
    family.users.create!(
      email: 'ios-shortcut@example.com',
      password: 'password123',
      password_confirmation: 'password123'
    )
  end

  let(:ios_api_key) do
    ApiKey.create!(
      user: user,
      name: 'Apple Pay iOS Shortcut',
      key: ApiKey.generate_secure_key,
      scopes: %w[ios_shortcut],
      source: 'ios_shortcut'
    )
  end

  let(:read_only_key) do
    ApiKey.create!(
      user: user,
      name: 'Read Only Key',
      key: ApiKey.generate_secure_key,
      scopes: %w[read],
      source: 'web'
    )
  end

  let(:'X-Api-Key') { ios_api_key.plain_key }

  let!(:category) do
    family.categories.create!(
      name: 'Supermercado',
      color: '#4da568',
      lucide_icon: 'shopping-bag'
    )
  end

  let!(:credit_card_account) do
    Account.create!(
      family: family,
      owner: user,
      name: 'Itaú Visa',
      balance: 500_000,
      currency: 'PYG',
      card_identifier: '4421',
      accountable: CreditCard.create!(
        issuer_code: 'itau_py',
        card_network: 'visa',
        wallet_card_name: 'Itau Visa',
        credit_limit: 5_000_000
      )
    )
  end

  path '/api/v1/ios_shortcuts/metadata' do
    get 'Retrieve categories and Apple Wallet card mappings for iOS Shortcuts' do
      tags 'iOS Shortcuts'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'metadata retrieved' do
        schema '$ref' => '#/components/schemas/IosShortcutMetadataResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { 'invalid_key' }
        run_test!
      end

      response '403', 'insufficient scope' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { read_only_key.plain_key }
        run_test!
      end
    end
  end

  path '/api/v1/ios_shortcuts/expenses' do
    post 'Record an Apple Pay or iOS Shortcut purchase' do
      tags 'iOS Shortcuts'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'

      parameter name: :expense, in: :body, schema: {
        type: :object,
        required: %w[amount],
        properties: {
          account_id: { type: :string, format: :uuid, description: 'Optional explicit target account ID' },
          wallet_card_name: { type: :string, description: 'Apple Wallet card name (Shortcut Card or Name input)' },
          card_identifier: { type: :string, description: 'Optional 4-digit card ending' },
          institution_name: { type: :string, description: 'Optional institution fallback' },
          amount: { type: :string, description: 'Amount string or number (e.g. "Gs. 35.000", "$12.50")' },
          currency: { type: :string, description: 'Optional ISO currency code override' },
          merchant: { type: :string, description: 'Merchant name from Apple Pay' },
          item: { type: :string, nullable: true },
          category_id: { type: :string, format: :uuid, nullable: true },
          category_name: { type: :string, nullable: true },
          notes: { type: :string, nullable: true },
          timestamp: { type: :string, format: :'date-time', nullable: true },
          installments: { type: :integer, minimum: 1, nullable: true },
          latitude: { type: :number, nullable: true },
          longitude: { type: :number, nullable: true },
          device: { type: :string, nullable: true },
          ai_categorize: { type: :boolean, nullable: true },
          external_id: { type: :string, nullable: true }
        }
      }

      response '201', 'Apple Pay purchase recorded' do
        schema '$ref' => '#/components/schemas/IosShortcutExpenseResponse'

        let(:expense) do
          {
            wallet_card_name: 'Itau Visa',
            amount: 'Gs. 35.000',
            merchant: 'Biggie Express',
            timestamp: Time.current.iso8601,
            device: 'iPhone 16 Pro'
          }
        end

        run_test!
      end

      response '200', 'duplicate Apple Pay purchase ignored idempotently' do
        schema '$ref' => '#/components/schemas/IosShortcutExpenseResponse'

        let(:expense) do
          payload = {
            wallet_card_name: 'Itau Visa',
            amount: 'Gs. 35.000',
            merchant: 'Biggie Express Duplicate',
            timestamp: Time.current.iso8601
          }
          InboundPurchase::Processor.new(payload, family: family, user: user, source: 'apple_pay').process
          payload
        end

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { 'invalid_key' }
        let(:expense) { { amount: '35000', merchant: 'Biggie' } }
        run_test!
      end

      response '403', 'insufficient scope' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { read_only_key.plain_key }
        let(:expense) { { amount: '35000', merchant: 'Biggie' } }
        run_test!
      end

      response '422', 'unprocessable entity' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:expense) { { wallet_card_name: 'Unknown Card', amount: 'invalid' } }
        run_test!
      end
    end
  end
end
