# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 Credit Card Installment Plans', type: :request do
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
      email: 'cc-plans@example.com',
      password: 'password123',
      password_confirmation: 'password123'
    )
  end

  let(:api_key) do
    ApiKey.create!(
      user: user,
      name: 'API Docs Key',
      key: ApiKey.generate_secure_key,
      scopes: %w[read_write],
      source: 'web'
    )
  end

  let(:'X-Api-Key') { api_key.plain_key }

  let(:credit_card_account) do
    Account.create!(
      family: family,
      owner: user,
      name: 'Itaú Visa Gold',
      balance: 1_500_000,
      currency: 'PYG',
      accountable: CreditCard.create!(
        issuer_code: 'itau_py',
        card_network: 'visa',
        credit_limit: 10_000_000,
        closing_day: 20,
        due_day: 5
      )
    )
  end

  let(:account_id) { credit_card_account.id }

  let(:existing_plan) do
    credit_card_account.credit_card.add_installment_plan!(
      merchant: 'Nissei',
      total_amount: 3_000_000,
      currency: 'PYG',
      installments_count: 6,
      paid_installments: 1,
      start_date: Date.current.to_s
    )
  end

  path '/api/v1/accounts/{account_id}/installment_plans' do
    parameter name: :account_id, in: :path, required: true, description: 'Credit card Account ID',
              schema: { type: :string, format: :uuid }

    get 'List installment plans for a credit card account' do
      tags 'Credit Card Installment Plans'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'
      parameter name: :months, in: :query, type: :integer, required: false,
                description: 'Projection horizon in months (default: 12, max: 24)'
      parameter name: :include_completed, in: :query, type: :boolean, required: false,
                description: 'Include completed or cancelled plans (default: false)'

      before { existing_plan }

      response '200', 'installment plans listed' do
        schema '$ref' => '#/components/schemas/InstallmentPlanCollection'
        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { 'invalid_key' }
        run_test!
      end

      response '404', 'credit card account not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:account_id) { SecureRandom.uuid }
        run_test!
      end
    end

    post 'Create an installment plan on a credit card account' do
      tags 'Credit Card Installment Plans'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'

      parameter name: :installment_plan, in: :body, schema: {
        type: :object,
        properties: {
          installment_plan: {
            type: :object,
            required: %w[merchant total_amount installments_count],
            properties: {
              merchant: { type: :string },
              merchant_name: { type: :string },
              description: { type: :string, nullable: true },
              total_amount: { type: :number },
              currency: { type: :string },
              installments_count: { type: :integer, minimum: 1 },
              total_installments: { type: :integer, minimum: 1 },
              paid_installments: { type: :integer, minimum: 0 },
              installment_amount: { type: :number },
              interest_rate: { type: :number, minimum: 0 },
              start_date: { type: :string, format: :date }
            }
          }
        }
      }

      response '201', 'installment plan created' do
        schema '$ref' => '#/components/schemas/InstallmentPlanResponse'

        let(:installment_plan) do
          {
            installment_plan: {
              merchant: 'Tupi Electrodomésticos',
              description: 'Heladera',
              total_amount: 4_800_000,
              currency: 'PYG',
              installments_count: 12,
              paid_installments: 0,
              start_date: Date.current.iso8601
            }
          }
        end

        run_test!
      end

      response '422', 'validation failed' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:installment_plan) do
          {
            installment_plan: {
              merchant: '',
              total_amount: 0,
              installments_count: 0
            }
          }
        end

        run_test!
      end
    end
  end

  path '/api/v1/accounts/{account_id}/installment_plans/{id}' do
    parameter name: :account_id, in: :path, required: true, description: 'Credit card Account ID',
              schema: { type: :string, format: :uuid }
    parameter name: :id, in: :path, required: true, description: 'Installment Plan ID',
              schema: { type: :string, format: :uuid }

    let(:id) { existing_plan['id'] }

    patch 'Update an installment plan' do
      tags 'Credit Card Installment Plans'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'

      parameter name: :installment_plan, in: :body, schema: {
        type: :object,
        properties: {
          installment_plan: {
            type: :object,
            properties: {
              merchant: { type: :string },
              merchant_name: { type: :string },
              description: { type: :string, nullable: true },
              total_amount: { type: :number },
              currency: { type: :string },
              installments_count: { type: :integer, minimum: 1 },
              total_installments: { type: :integer, minimum: 1 },
              paid_installments: { type: :integer, minimum: 0 },
              installment_amount: { type: :number },
              interest_rate: { type: :number, minimum: 0 },
              start_date: { type: :string, format: :date },
              status: { type: :string, enum: %w[active completed cancelled] }
            }
          }
        }
      }

      response '200', 'installment plan updated' do
        schema '$ref' => '#/components/schemas/InstallmentPlanResponse'

        let(:installment_plan) do
          { installment_plan: { paid_installments: 2 } }
        end

        run_test!
      end

      response '404', 'installment plan not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:id) { SecureRandom.uuid }
        let(:installment_plan) { { installment_plan: { paid_installments: 2 } } }
        run_test!
      end
    end

    delete 'Delete an installment plan' do
      tags 'Credit Card Installment Plans'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'installment plan deleted' do
        schema '$ref' => '#/components/schemas/DeleteResponse'
        run_test!
      end

      response '404', 'installment plan not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:id) { SecureRandom.uuid }
        run_test!
      end
    end
  end
end
