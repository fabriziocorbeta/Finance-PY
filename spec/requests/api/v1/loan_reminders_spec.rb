# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Api::V1::LoanReminders", type: :request do
  path "/api/v1/loans/reminders" do
    get "List upcoming loan payment reminders" do
      tags "Loans"
      produces "application/json"
      security [ { ApiKeyAuth: [] } ]

      response "200", "reminders retrieved" do
        schema type: :object,
          properties: {
            reminders: {
              type: :array,
              items: {
                type: :object,
                properties: {
                  loan_id: { type: :string, format: :uuid },
                  account_id: { type: :string, format: :uuid },
                  account_name: { type: :string },
                  title: { type: :string },
                  body: { type: :string },
                  due_date: { type: :string, format: :date },
                  days_until_due: { type: :integer },
                  tag: { type: :string },
                  remaining_principal: { type: :number },
                  currency: { type: :string }
                }
              }
            }
          }
        run_test!
      end
    end
  end
end
